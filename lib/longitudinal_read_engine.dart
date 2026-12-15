/// Longitudinal Read Engine.
///
/// Condenses an append-only, timestamped history into a deterministic reading
/// (a pattern over time). The reduction rule is yours, supplied as a
/// [LongitudinalReducer]; any number of different readings can share the one
/// engine.
///
/// The engine owns ordering, windowing, day/week/month bucketing, the trend
/// series, change-since-last, and the empty / first-use / determinism
/// guarantees. It does not own your vocabulary, your copy, or what an entry or
/// a pattern means in your app.
///
/// Pure Dart: no Flutter, no backend, no I/O. The same history always gives the
/// same reading; a reading on day 30 differs from day 3 only because the stored
/// history changed in between.
library;

export 'src/honesty.dart';
export 'src/longitudinal_engine.dart';
export 'src/longitudinal_reading.dart';
export 'src/longitudinal_reducer.dart';
export 'src/read_window.dart';
