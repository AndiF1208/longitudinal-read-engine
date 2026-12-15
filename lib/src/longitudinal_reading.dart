/// Optional provenance contract for reading value objects.
///
/// It carries no domain vocabulary, only how much real stored evidence the read
/// stands on, so every reading can offer the same honesty guarantees:
///   * don't over-claim from n = 1 ([isProvisional]),
///   * be honest about the stored window, never pretend to be all-time when the
///     underlying store is capped ([basedOnEntries]),
///   * have a well-defined empty state ([isEmpty]) so the UI never shows a
///     pattern that doesn't exist.
///
/// Implementing this is optional; the engine works with any `Out` type.
/// Implementing it lets tests and UI check provenance the same way for every
/// reading.
abstract class LongitudinalReading {
  /// No stored evidence at all (history was empty inside the window).
  bool get isEmpty;

  /// Below the reducer's confidence threshold — the UI should say "keep going"
  /// instead of naming a strong pattern from too little data.
  bool get isProvisional;

  /// Exact count of stored entries this read was computed from (the honest
  /// window, never "all-time" when the store is capped).
  int get basedOnEntries;
}
