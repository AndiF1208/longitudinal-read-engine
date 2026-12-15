/// Time bucketing granularity the engine provides so reducers don't each
/// reimplement it.
enum Bucket { day, week, month }

/// The window a [LongitudinalReducer] reads over.
///
/// The clock ([now]) is injected for testability and is used ONLY for span
/// filtering and bucket boundaries — never as a source of content novelty. A
/// reducer that derives meaning from [now] (rather than from the stored history)
/// breaks the honesty invariant.
class ReadWindow {
  const ReadWindow({
    required this.now,
    this.spanDays,
    this.bucket = Bucket.week,
  }) : assert(spanDays == null || spanDays > 0, 'spanDays must be > 0 or null');

  /// Injected clock. Used only for span filtering + bucket boundaries.
  final DateTime now;

  /// null = all stored history; otherwise only entries within the last
  /// [spanDays] days of [now] are read.
  final int? spanDays;

  /// day | week | month bucketing for the trend series.
  final Bucket bucket;

  /// Oldest timestamp still inside the window, or null for all-history.
  DateTime? get earliest =>
      spanDays == null ? null : now.subtract(Duration(days: spanDays!));

  /// Whether a timestamp falls inside this window. Future-dated stamps (clock
  /// skew) are tolerated, never excluded.
  bool includes(DateTime t) {
    final lo = earliest;
    if (lo != null && t.isBefore(lo)) return false;
    return true;
  }

  ReadWindow copyWith({
    DateTime? now,
    int? spanDays,
    Bucket? bucket,
    bool clearSpan = false,
  }) =>
      ReadWindow(
        now: now ?? this.now,
        spanDays: clearSpan ? null : (spanDays ?? this.spanDays),
        bucket: bucket ?? this.bucket,
      );
}
