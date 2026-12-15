## 0.1.0

- Initial release.
- `LongitudinalEngine`: window filtering, day/week/month bucketing with stable
  keys (`2026-06-22`, `2026-W25`, `2026-06`), trend series, trend slope and
  change-since-last.
- `LongitudinalReducer`: plug in your own pure fold from history to a reading.
- `ReadWindow`: injected clock, optional span in days, bucket size.
- `LongitudinalReading`: optional provenance contract (`isEmpty`,
  `isProvisional`, `basedOnEntries`).
- `checkReducerHonesty`: checks a reducer is deterministic, empty-safe and
  monotone to evidence.
