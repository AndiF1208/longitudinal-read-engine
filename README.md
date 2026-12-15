# longitudinal_read_engine

[![CI](https://github.com/AndiF1208/longitudinal-read-engine/actions/workflows/ci.yml/badge.svg)](https://github.com/AndiF1208/longitudinal-read-engine/actions/workflows/ci.yml)

A dependency-free Dart package for time series bucketing and trend calculations that turns stored history into daily, weekly, or monthly summaries for journaling and habit analytics.

## Features

- Day, ISO week, and month buckets with optional time-window filtering.
- Stable timestamp sorting without modifying the input list.
- Custom metrics, trend series, and numeric changes between readings.
- Domain-specific reducers with optional entry counts and provisional-state metadata.
- Reducer checks for repeatability, empty results, and nondecreasing metrics.

## Installation

Requires Dart `^3.8.0`; Flutter is not required.

When the package is available on pub.dev:

```sh
dart pub add longitudinal_read_engine
```

Or add the dependency to `pubspec.yaml`:

```yaml
dependencies:
  longitudinal_read_engine: ^0.1.0
```

To use the Git repository directly, including before publication on pub.dev:

```yaml
dependencies:
  longitudinal_read_engine:
    git:
      url: https://github.com/AndiF1208/longitudinal-read-engine
```

Run `dart pub get` after editing `pubspec.yaml`.

## Usage

This [example](example/example.dart) uses weekly aggregation to calculate average mood scores and show a trend over time.

```dart
import 'package:longitudinal_read_engine/longitudinal_read_engine.dart';

/// One stored mood-journal entry: when it was written and a 1-5 score.
class MoodEntry {
  const MoodEntry(this.at, this.score);
  final DateTime at;
  final int score;
}

/// The reading your app shows: weekly average trend and its direction.
class MoodReading implements LongitudinalReading {
  const MoodReading(this.weekly, this.slope, this.basedOnEntries);
  final List<TrendPoint> weekly;
  final double slope;

  @override
  final int basedOnEntries;
  @override
  bool get isEmpty => basedOnEntries == 0;
  @override
  bool get isProvisional => basedOnEntries < 5;
}

/// The only domain-specific part: how entries fold into a reading.
class MoodReducer extends LongitudinalReducer<MoodEntry, MoodReading> {
  const MoodReducer();
  static const _engine = LongitudinalEngine();

  @override
  MoodReading reduce(List<MoodEntry> history, {required ReadWindow window}) {
    final buckets = _engine.bucketize(history, (e) => e.at, window);
    final weekly = _engine.trendSeries<MoodEntry>(
      buckets,
      (items) =>
          items.map((e) => e.score).reduce((a, b) => a + b) / items.length,
    );
    final n = buckets.fold<int>(0, (sum, b) => sum + b.count);
    return MoodReading(weekly, _engine.trendSlope(weekly), n);
  }
}

void main() {
  final history = [
    MoodEntry(DateTime(2026, 3, 2), 2),
    MoodEntry(DateTime(2026, 3, 4), 3),
    MoodEntry(DateTime(2026, 3, 10), 3),
    MoodEntry(DateTime(2026, 3, 12), 4),
    MoodEntry(DateTime(2026, 3, 17), 5),
  ];
  final window = ReadWindow(now: DateTime(2026, 3, 20), spanDays: 28);

  final reading = const LongitudinalEngine().read(
    history,
    const MoodReducer(),
    window: window,
  );

  for (final p in reading.weekly) {
    print(
      '${p.bucketKey}: avg ${p.value.toStringAsFixed(1)} (${p.count} entries)',
    );
  }
  final direction = reading.slope > 0
      ? 'up'
      : reading.slope < 0
      ? 'down'
      : 'flat';
  print(
    'trend: $direction '
    '(${reading.slope.toStringAsFixed(1)}), based on ${reading.basedOnEntries} '
    'entries, provisional: ${reading.isProvisional}',
  );
}
```

Output:

```text
2026-W10: avg 2.5 (2 entries)
2026-W11: avg 3.5 (2 entries)
2026-W12: avg 5.0 (1 entries)
trend: up (2.5), based on 5 entries, provisional: false
```

The five-entry provisional threshold belongs to this example's `MoodReading`; your reading type defines its own threshold.

## API overview

| Public type | Purpose |
| --- | --- |
| [`LongitudinalEngine`](lib/src/longitudinal_engine.dart) | Provides `read`, `bucketize`, `trendSeries`, `trendSlope`, and `changeSince`. |
| [`LongitudinalReducer<In, Out>`](lib/src/longitudinal_reducer.dart) | Implements `reduce(history, window: window)` to turn your entries into a reading. |
| [`ReadWindow`](lib/src/read_window.dart) | Holds the injected `now`, optional `spanDays`, and bucket granularity, which defaults to weekly. |
| [`Bucket`](lib/src/read_window.dart) | Selects `day`, `week`, or `month` aggregation. |
| [`Bucketed<In>`](lib/src/longitudinal_engine.dart) | Contains a bucket key, inclusive local start, exclusive local end, timestamp-sorted items, and count. |
| [`TrendPoint`](lib/src/longitudinal_engine.dart) | Contains a bucket key, numeric metric value, and entry count. |
| [`LongitudinalReading`](lib/src/longitudinal_reading.dart) | Optional interface exposing `isEmpty`, `isProvisional`, and `basedOnEntries`. |
| [`HonestyReport`](lib/src/honesty.dart) | Contains `deterministic`, `emptySafe`, `monotone`, and their combined `ok` result. |

A few behavior details matter when writing a reducer:

- `read` delegates directly to `reducer.reduce`; the reducer calls `bucketize` when it needs filtering and sorting.
- `trendSeries` preserves the supplied bucket order; `bucketize` supplies buckets in timestamp order.
- `trendSlope` returns the last value minus the first value, or `0` for fewer than two points; `changeSince` returns the current extracted value minus the previous one.
- Bucket keys use each timestamp's calendar fields, while bucket boundaries use local `DateTime` values; the engine does not normalize timestamps to a common timezone.

## Testing your reducer

[`checkReducerHonesty`](lib/src/honesty.dart) checks repeatability using your equality function, compares the empty result with `emptyReading`, and optionally checks whether adding one supporting entry keeps a chosen metric nondecreasing.

Using the example's types, add this inside `main()` after `history` and `window` are defined:

```dart
final report = checkReducerHonesty<MoodEntry, MoodReading>(
  const MoodReducer(),
  history,
  window: window,
  emptyReading: const MoodReading([], 0, 0),
  equals: (a, b) =>
      a.basedOnEntries == b.basedOnEntries &&
      a.slope == b.slope &&
      a.weekly.length == b.weekly.length &&
      a.weekly.asMap().entries.every((entry) {
        final x = entry.value;
        final y = b.weekly[entry.key];
        return x.bucketKey == y.bucketKey &&
            x.value == y.value &&
            x.count == y.count;
      }),
  supportingEntry: MoodEntry(DateTime(2026, 3, 18), 5),
  metric: (reading) => reading.slope,
);
if (!report.ok) throw StateError(report.toString());
```

The monotonicity check evaluates `metric(after) >= metric(before)` only when both `supportingEntry` and `metric` are provided; otherwise, `monotone` defaults to `true` without running that check.

These checks cover the supplied inputs, and exceptions propagate to the caller; the helper has no test-framework dependency.

## FAQ

### Is it deterministic?

`longitudinal_read_engine` produces repeatable results for the same ordered history, window, and timezone when your reducer and callbacks are pure and deterministic.

### Does it need Flutter?

`longitudinal_read_engine` is pure Dart, requires SDK `^3.8.0`, and has no runtime dependencies or Flutter requirement.

### How are weeks bucketed?

Weekly bucket keys use ISO 8601 Monday–Sunday week numbering and the ISO week-year calculated from each timestamp's calendar date, producing keys such as `2026-W10`.

### What happens with bad or future timestamps?

If `timeOf` throws, `bucketize` substitutes Unix epoch zero and applies the normal optional lower-bound filter; future timestamps remain included because `ReadWindow` has no upper time bound.

### Does it store data?

`longitudinal_read_engine` processes caller-supplied in-memory lists and provides no persistence or networking, leaving storage to your application.

### Are missing periods filled?

`longitudinal_read_engine` emits only buckets containing included entries, so missing days, weeks, or months do not automatically create zero-valued trend points.

## License

[MIT](LICENSE).
