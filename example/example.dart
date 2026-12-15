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
