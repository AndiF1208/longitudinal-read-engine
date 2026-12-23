import 'longitudinal_reducer.dart';
import 'read_window.dart';

/// A contiguous bucket of history items sharing one [Bucket] period.
class Bucketed<In> {
  const Bucketed({
    required this.key,
    required this.start,
    required this.end,
    required this.items,
  });

  /// Canonical, platform-stable key (e.g. `2026-06-22` / `2026-W25` / `2026-06`).
  final String key;

  /// Inclusive local start of the bucket period.
  final DateTime start;

  /// Exclusive local end of the bucket period.
  final DateTime end;

  /// Items in this bucket, in defensively time-sorted (stable) order.
  final List<In> items;

  int get count => items.length;
}

/// One point of a deterministic trend series (one [Bucket] period).
class TrendPoint {
  const TrendPoint({
    required this.bucketKey,
    required this.value,
    required this.count,
  });

  final String bucketKey;
  final double value;
  final int count;
}

/// The engine: windowing / bucketing / trend-series / change-since-last /
/// determinism. It delegates the domain-specific fold to a
/// [LongitudinalReducer] and knows nothing about your vocabulary. Stateless and
/// deterministic — construct once (`const`) and reuse.
class LongitudinalEngine {
  const LongitudinalEngine();

  /// Read [history] through [reducer]. A pure pass-through so the determinism
  /// guarantee and the "engine owns the read entrypoint" contract live in one
  /// place.
  Out read<In, Out>(
    List<In> history,
    LongitudinalReducer<In, Out> reducer, {
    required ReadWindow window,
  }) => reducer.reduce(history, window: window);

  /// Group timestamped [history] into [ReadWindow.bucket] buckets, ascending by
  /// time.
  ///
  /// Defensive by contract: never mutates [history], filters by the window span,
  /// stable-sorts (ties keep original order ⇒ deterministic), and tolerates
  /// zero / out-of-order / future timestamps. A `timeOf` that throws counts as
  /// Unix epoch 0, so the item is dropped when `spanDays` excludes that date.
  /// Timestamps at the limits of the [DateTime] range are not supported.
  List<Bucketed<In>> bucketize<In>(
    List<In> history,
    DateTime Function(In) timeOf,
    ReadWindow window,
  ) {
    final dated = <_Dated<In>>[];
    for (var i = 0; i < history.length; i++) {
      final item = history[i];
      DateTime t;
      try {
        t = timeOf(item);
      } catch (_) {
        t = _epoch; // malformed → oldest, never throw
      }
      if (!window.includes(t)) continue;
      dated.add(_Dated<In>(t, item, i));
    }
    dated.sort((a, b) {
      final c = a.t.compareTo(b.t);
      return c != 0
          ? c
          : a.idx.compareTo(b.idx); // stable tie-break ⇒ deterministic
    });

    // Group by period key (not by adjacency), so mixed UTC/local timestamps
    // never split one period into two buckets.
    final byKey = <String, Bucketed<In>>{};
    for (final d in dated) {
      final k = _bucketKey(d.t, window.bucket);
      byKey
          .putIfAbsent(
            k,
            () => Bucketed<In>(
              key: k,
              start: _bucketStart(d.t, window.bucket),
              end: _bucketEnd(d.t, window.bucket),
              items: <In>[],
            ),
          )
          .items
          .add(d.item);
    }
    return byKey.values.toList()..sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  }

  /// Build a deterministic trend series from [buckets] using your [metric]
  /// over each bucket's items (e.g. mean mood score, habit completion rate).
  /// The series is ascending in time.
  List<TrendPoint> trendSeries<In>(
    List<Bucketed<In>> buckets,
    double Function(List<In> items) metric,
  ) => [
    for (final b in buckets)
      TrendPoint(bucketKey: b.key, value: metric(b.items), count: b.count),
  ];

  /// First→last delta of a trend series (its sign = the direction the read is
  /// moving). 0 for fewer than two points.
  double trendSlope(List<TrendPoint> series) =>
      series.length < 2 ? 0 : series.last.value - series.first.value;

  /// Change-since-last: numeric delta between a previously-seen read and the
  /// current one, via a caller-supplied field extractor. The caller decides what
  /// "previous" means (e.g. the reading shown at the last app open).
  double changeSince<Out>(
    Out previous,
    Out current,
    double Function(Out) valueOf,
  ) => valueOf(current) - valueOf(previous);

  // ---- bucket math (local-day boundaries, platform-stable keys) ----

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  String _bucketKey(DateTime t, Bucket b) {
    switch (b) {
      case Bucket.day:
        return '${_pad4(t.year)}-${_pad2(t.month)}-${_pad2(t.day)}';
      case Bucket.week:
        return '${_pad4(_isoWeekYear(t))}-W${_pad2(_isoWeek(t))}';
      case Bucket.month:
        return '${_pad4(t.year)}-${_pad2(t.month)}';
    }
  }

  DateTime _bucketStart(DateTime t, Bucket b) {
    switch (b) {
      case Bucket.day:
        return DateTime(t.year, t.month, t.day);
      case Bucket.week:
        // Calendar arithmetic (not 24h durations), so DST never shifts Monday.
        return DateTime(t.year, t.month, t.day - (t.weekday - 1));
      case Bucket.month:
        return DateTime(t.year, t.month, 1);
    }
  }

  DateTime _bucketEnd(DateTime t, Bucket b) {
    switch (b) {
      case Bucket.day:
        final s = _bucketStart(t, b);
        return DateTime(s.year, s.month, s.day + 1);
      case Bucket.week:
        final s = _bucketStart(t, b);
        return DateTime(s.year, s.month, s.day + 7);
      case Bucket.month:
        return t.month == 12
            ? DateTime(t.year + 1, 1, 1)
            : DateTime(t.year, t.month + 1, 1);
    }
  }

  static String _pad2(int n) => n.toString().padLeft(2, '0');
  static String _pad4(int n) => n.toString().padLeft(4, '0');

  // ISO-8601 week: the week (Mon–Sun) containing the year's first Thursday.
  // Computed on UTC calendar dates so a DST hour never shifts the day count.
  static int _isoWeek(DateTime date) {
    final d = DateTime.utc(date.year, date.month, date.day);
    final thursday = d.add(Duration(days: 4 - d.weekday));
    final firstDayOfYear = DateTime.utc(thursday.year, 1, 1);
    return (thursday.difference(firstDayOfYear).inDays / 7).floor() + 1;
  }

  static int _isoWeekYear(DateTime date) {
    final d = DateTime.utc(date.year, date.month, date.day);
    final thursday = d.add(Duration(days: 4 - d.weekday));
    return thursday.year;
  }
}

class _Dated<In> {
  _Dated(this.t, this.item, this.idx);
  final DateTime t;
  final In item;
  final int idx;
}
