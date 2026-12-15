import 'longitudinal_reducer.dart';
import 'read_window.dart';

/// Result of the reducer honesty checks.
///
/// A reading must be a pure function of real stored history, with no invented
/// interpretation. These three properties check that in one place, so every
/// reducer can be held to the same standard.
class HonestyReport {
  const HonestyReport({
    required this.deterministic,
    required this.emptySafe,
    required this.monotone,
  });

  /// Same history ⇒ same read (run twice, deep-equal).
  final bool deterministic;

  /// `[]` ⇒ the reducer's declared `emptyReading`, and never throws.
  final bool emptySafe;

  /// Adding one supporting entry can only move the read in the direction that
  /// entry supports (checked only when a supporting entry + metric are given).
  final bool monotone;

  bool get ok => deterministic && emptySafe && monotone;

  @override
  String toString() =>
      'HonestyReport(deterministic: $deterministic, emptySafe: $emptySafe, '
      'monotone: $monotone)';
}

/// Reusable honesty harness any reducer can be run through.
///
/// Pure Dart, no test-framework dependency: it returns booleans that your own
/// tests assert on, so this package never depends on `test` or `flutter_test`
/// at runtime.
HonestyReport checkReducerHonesty<In, Out>(
  LongitudinalReducer<In, Out> reducer,
  List<In> history, {
  required ReadWindow window,
  required Out emptyReading,
  required bool Function(Out a, Out b) equals,
  In? supportingEntry,
  double Function(Out)? metric,
}) {
  // (a) deterministic — same history ⇒ same read.
  final a = reducer.reduce(history, window: window);
  final b = reducer.reduce(List<In>.of(history), window: window);
  final deterministic = equals(a, b);

  // (b) empty-safe — [] ⇒ emptyReading, no throw.
  final onEmpty = reducer.reduce(<In>[], window: window);
  final emptySafe = equals(onEmpty, emptyReading);

  // (c) monotone to evidence — adding a supporting entry never moves the read
  //     against it.
  var monotone = true;
  if (supportingEntry != null && metric != null) {
    final before = metric(reducer.reduce(history, window: window));
    final after = metric(
      reducer.reduce([...history, supportingEntry], window: window),
    );
    monotone = after >= before;
  }

  return HonestyReport(
    deterministic: deterministic,
    emptySafe: emptySafe,
    monotone: monotone,
  );
}
