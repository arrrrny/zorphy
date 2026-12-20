# Test List — 1199: one A+ lint baseline across the three packages

Companion to `tdd/cycle-log.md` in this directory, which carries the
RED→GREEN evidence for the cycle. States: `pending → red → green →
refactored`.

The baseline is one contract shared by `zorphy_annotation`, `zorphy` and
`zorphy_migrator`; each row is asserted for every package.

## Cycle 1 — the A+ lint baseline

| ID | Behavior | Test file | State |
|----|----------|-----------|-------|
| A1 | Every package's `analysis_options.yaml` includes `package:lints/recommended.yaml` | `zorphy/test/release/analysis_options_baseline_test.dart` | green |
| A2 | `dead_code`, `unused_import` and `unused_local_variable` are promoted to errors | `zorphy/test/release/analysis_options_baseline_test.dart` | green |
| A3 | The strict language flags are enabled | `zorphy/test/release/analysis_options_baseline_test.dart` | green |
| A4 | `unawaited_futures`, `discarded_futures`, `cancel_subscriptions`, `close_sinks`, `unnecessary_this` and `avoid_dynamic_calls` are enabled | `zorphy/test/release/analysis_options_baseline_test.dart` | green |
| A5 | The three packages analyze clean under the new baseline | `dart analyze --fatal-infos` in each package | green |
