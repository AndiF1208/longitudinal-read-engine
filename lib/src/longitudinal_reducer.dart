import 'read_window.dart';

/// A pure reduction from a stored history into a reading.
///
/// `In`  = your stored entry type (e.g. a mood-journal entry or a habit check-in).
/// `Out` = your reading value object (e.g. a weekly mood summary).
///
/// The reducer is the only domain-specific part. The engine owns
/// ordering/windowing/bucketing/trend/determinism; the reducer owns the fold
/// and your vocabulary.
///
/// [reduce] MUST be a pure function of [history] and [window]: no clock (other
/// than [ReadWindow.now] for span filtering), no `Random`, no I/O, no network.
/// Same history and window ⇒ same reading.
abstract class LongitudinalReducer<In, Out> {
  const LongitudinalReducer();

  /// Fold the (possibly unsorted) [history] into a reading over [window].
  /// [LongitudinalEngine.bucketize] handles ordering defensively, so
  /// the reducer may pass [history] straight through.
  Out reduce(List<In> history, {required ReadWindow window});
}
