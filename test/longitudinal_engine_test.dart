import 'package:longitudinal_read_engine/longitudinal_read_engine.dart';
import 'package:test/test.dart';

/// A trivial, vocabulary-free reducer used ONLY to exercise the generic engine.
/// It proves the engine carries domain meaning entirely through the supplied
/// reducer + metric — the engine itself knows nothing about "events".
class _Event {
  const _Event(this.at, this.weight);
  final DateTime at;
  final double weight;
}

class _SumReading implements LongitudinalReading {
  const _SumReading(this.total, this.n, this.slope);
  final double total;
  final int n;
  final double slope;

  @override
  bool get isEmpty => n == 0;
  @override
  bool get isProvisional => n < 3;
  @override
  int get basedOnEntries => n;

  @override
  bool operator ==(Object other) =>
      other is _SumReading &&
      other.total == total &&
      other.n == n &&
      other.slope == slope;
  @override
  int get hashCode => Object.hash(total, n, slope);
}

class _SumReducer extends LongitudinalReducer<_Event, _SumReading> {
  const _SumReducer();
  static const engine = LongitudinalEngine();

  @override
  _SumReading reduce(List<_Event> history, {required ReadWindow window}) {
    final buckets = engine.bucketize<_Event>(history, (e) => e.at, window);
    final series = engine.trendSeries<_Event>(
      buckets,
      (items) => items.fold<double>(0, (s, e) => s + e.weight),
    );
    final total = series.fold<double>(0, (s, p) => s + p.value);
    final n = buckets.fold<int>(0, (s, b) => s + b.count);
    return _SumReading(total, n, engine.trendSlope(series));
  }
}

void main() {
  const engine = LongitudinalEngine();
  final now = DateTime(2026, 6, 22, 12);
  const reducer = _SumReducer();
  const empty = _SumReading(0, 0, 0);

  group('empty + first-use states', () {
    test('empty history never throws and yields the empty reading', () {
      final r = reducer.reduce(const [], window: ReadWindow(now: now));
      expect(r, empty);
      expect(r.isEmpty, isTrue);
    });

    test('buckets of an empty history support firstWhere with orElse', () {
      final window = ReadWindow(now: now);
      final buckets = engine.bucketize<_Event>([], (e) => e.at, window);
      final none = Bucketed<_Event>(key: '', start: now, end: now, items: []);
      expect(buckets.firstWhere((b) => true, orElse: () => none), none);
    });

    test('single entry is flagged provisional (no over-claim from n=1)', () {
      final r = reducer.reduce([
        _Event(DateTime(2026, 6, 22, 9), 1),
      ], window: ReadWindow(now: now));
      expect(r.basedOnEntries, 1);
      expect(r.isProvisional, isTrue);
      expect(r.isEmpty, isFalse);
    });
  });

  group('determinism', () {
    test('same history => identical reading (deep-equal, run twice)', () {
      final history = [
        _Event(DateTime(2026, 6, 1, 8), 2),
        _Event(DateTime(2026, 6, 10, 8), 5),
        _Event(DateTime(2026, 6, 20, 8), 1),
      ];
      final a = reducer.reduce(history, window: ReadWindow(now: now));
      final b = reducer.reduce(history, window: ReadWindow(now: now));
      expect(a, b);
    });

    test('input ordering does not change the reading (engine sorts)', () {
      final ordered = [
        _Event(DateTime(2026, 6, 1, 8), 2),
        _Event(DateTime(2026, 6, 10, 8), 5),
        _Event(DateTime(2026, 6, 20, 8), 1),
      ];
      final shuffled = [ordered[2], ordered[0], ordered[1]];
      expect(
        reducer.reduce(ordered, window: ReadWindow(now: now)),
        reducer.reduce(shuffled, window: ReadWindow(now: now)),
      );
    });
  });

  group('bucketize', () {
    test('groups by week, ascending, contiguous, items in time order', () {
      final history = [
        _Event(DateTime(2026, 6, 20, 8), 1), // 2026-W25
        _Event(DateTime(2026, 6, 9, 8), 2), //  2026-W24
        _Event(DateTime(2026, 6, 10, 8), 3), // 2026-W24
      ];
      final buckets = engine.bucketize<_Event>(
        history,
        (e) => e.at,
        ReadWindow(now: now),
      );
      expect(buckets.map((b) => b.key).toList(), ['2026-W24', '2026-W25']);
      expect(buckets.first.items.map((e) => e.weight).toList(), [2, 3]);
      expect(buckets.last.count, 1);
    });

    test('years 9999 and 10000 stay in calendar order', () {
      final buckets = engine.bucketize<_Event>(
        [_Event(DateTime(10000, 6), 1), _Event(DateTime(9999, 6), 1)],
        (e) => e.at,
        ReadWindow(now: now),
      );
      expect(buckets.map((b) => b.start.year), [9999, 10000]);
    });

    test('day + month bucketing produce stable keys', () {
      final history = [
        _Event(DateTime(2026, 5, 31, 8), 1),
        _Event(DateTime(2026, 6, 1, 8), 1),
        _Event(DateTime(2026, 6, 1, 20), 1),
      ];
      final byDay = engine.bucketize<_Event>(
        history,
        (e) => e.at,
        ReadWindow(now: now, bucket: Bucket.day),
      );
      expect(byDay.map((b) => b.key).toList(), ['2026-05-31', '2026-06-01']);
      expect(byDay.last.count, 2);

      final byMonth = engine.bucketize<_Event>(
        history,
        (e) => e.at,
        ReadWindow(now: now, bucket: Bucket.month),
      );
      expect(byMonth.map((b) => b.key).toList(), ['2026-05', '2026-06']);
    });

    test('mixed UTC and local timestamps never split a period', () {
      // In a zone west of UTC the UTC entry's key falls between two local
      // entries of the previous day; keys must still be unique.
      final utc = DateTime.utc(2026, 6, 1);
      final local = utc.toLocal();
      final history = [
        _Event(local.subtract(const Duration(minutes: 30)), 1),
        _Event(utc, 1),
        _Event(local.add(const Duration(minutes: 30)), 1),
      ];
      final byDay = engine.bucketize<_Event>(
        history,
        (e) => e.at,
        ReadWindow(now: now, bucket: Bucket.day),
      );
      final keys = byDay.map((b) => b.key).toList();
      expect(keys.toSet().length, keys.length);
      expect(keys, List.of(keys)..sort());
      expect(byDay.fold<int>(0, (n, b) => n + b.count), 3);
    });

    test('week bounds use calendar days across DST changes', () {
      final b = engine.bucketize<_Event>(
        [_Event(DateTime(2026, 3, 28, 12), 1)],
        (e) => e.at,
        ReadWindow(now: DateTime(2026, 4, 1)),
      );
      expect(b.single.start, DateTime(2026, 3, 23));
      expect(b.single.end, DateTime(2026, 3, 30));
    });

    test('does not mutate the caller list', () {
      final history = [
        _Event(DateTime(2026, 6, 20, 8), 1),
        _Event(DateTime(2026, 6, 9, 8), 2),
      ];
      final before = List.of(history);
      engine.bucketize<_Event>(history, (e) => e.at, ReadWindow(now: now));
      expect(identical(history[0], before[0]), isTrue);
      expect(history.length, before.length);
    });
  });

  group('windowing', () {
    test('spanDays excludes entries older than the window', () {
      final history = [
        _Event(DateTime(2026, 6, 21, 8), 5), // inside last 7 days
        _Event(DateTime(2026, 5, 1, 8), 99), // outside
      ];
      final r = reducer.reduce(
        history,
        window: ReadWindow(now: now, spanDays: 7),
      );
      expect(r.basedOnEntries, 1);
      expect(r.total, 5);
    });

    test('future-dated entries (clock skew) are tolerated, not dropped', () {
      final history = [
        _Event(DateTime(2026, 7, 1, 8), 4), // after now
        _Event(DateTime(2026, 6, 21, 8), 1),
      ];
      final r = reducer.reduce(
        history,
        window: ReadWindow(now: now, spanDays: 30),
      );
      expect(r.basedOnEntries, 2);
    });
  });

  group('malformed timestamps', () {
    test('epoch-0 timestamp sorts oldest and never crashes', () {
      final history = [
        _Event(DateTime(2026, 6, 20, 8), 1),
        _Event(DateTime.fromMillisecondsSinceEpoch(0), 7),
      ];
      final buckets = engine.bucketize<_Event>(
        history,
        (e) => e.at,
        ReadWindow(now: now),
      );
      expect(buckets.first.items.first.weight, 7); // oldest first
    });

    test('a throwing timeOf is bucketed as oldest, never crashes the fold', () {
      final history = [
        _Event(DateTime(2026, 6, 20, 8), 1),
        _Event(DateTime(2026, 6, 21, 8), 2),
      ];
      var calls = 0;
      final buckets = engine.bucketize<_Event>(history, (e) {
        calls++;
        if (calls == 1) throw StateError('bad stamp');
        return e.at;
      }, ReadWindow(now: now));
      // The throwing item became epoch-oldest; total count preserved.
      final total = buckets.fold<int>(0, (s, b) => s + b.count);
      expect(total, 2);
    });
  });

  group('trend series + slope', () {
    test('rising weights produce a positive slope; falling, negative', () {
      final rising = [
        _Event(DateTime(2026, 6, 1, 8), 1),
        _Event(DateTime(2026, 6, 8, 8), 2),
        _Event(DateTime(2026, 6, 15, 8), 5),
      ];
      expect(
        reducer.reduce(rising, window: ReadWindow(now: now)).slope,
        greaterThan(0),
      );

      final falling = [
        _Event(DateTime(2026, 6, 1, 8), 9),
        _Event(DateTime(2026, 6, 8, 8), 2),
      ];
      expect(
        reducer.reduce(falling, window: ReadWindow(now: now)).slope,
        lessThan(0),
      );
    });
  });

  group('change-since-last', () {
    test('changeSince returns the signed delta of a caller-chosen field', () {
      final older = reducer.reduce([
        _Event(DateTime(2026, 6, 1, 8), 2),
      ], window: ReadWindow(now: now));
      final newer = reducer.reduce([
        _Event(DateTime(2026, 6, 1, 8), 2),
        _Event(DateTime(2026, 6, 10, 8), 3),
      ], window: ReadWindow(now: now));
      expect(engine.changeSince<_SumReading>(older, newer, (r) => r.total), 3);
    });
  });

  group('honesty harness', () {
    test(
      'passes deterministic + empty-safe + monotone for a clean reducer',
      () {
        final history = [
          _Event(DateTime(2026, 6, 1, 8), 2),
          _Event(DateTime(2026, 6, 10, 8), 3),
          _Event(DateTime(2026, 6, 20, 8), 1),
        ];
        final report = checkReducerHonesty<_Event, _SumReading>(
          reducer,
          history,
          window: ReadWindow(now: now),
          emptyReading: empty,
          equals: (a, b) => a == b,
          supportingEntry: _Event(DateTime(2026, 6, 21, 8), 4),
          metric: (r) => r.total, // more weight can only raise the total
        );
        expect(report.ok, isTrue, reason: report.toString());
      },
    );
  });
}
