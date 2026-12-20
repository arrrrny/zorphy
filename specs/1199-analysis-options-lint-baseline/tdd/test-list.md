# TDD Test List — 1199: one A+ lint baseline across the three packages

Feature: `zorphy_annotation`, `zorphy` and `zorphy_migrator` share one
`analysis_options.yaml` contract (lints include, promoted diagnostics, strict
language flags, lifecycle rules) and the tree analyzes clean under it.
Backfilled from `tdd/cycle-log.md` cycle 1.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Each package includes `package:lints/recommended.yaml` | `zorphy/test/release/analysis_options_baseline_test.dart` | DONE |
| 2 | `dead_code`, `unused_import` and `unused_local_variable` are promoted to errors | `zorphy/test/release/analysis_options_baseline_test.dart` | DONE |
| 3 | The strict language flags are set | `zorphy/test/release/analysis_options_baseline_test.dart` | DONE |
| 4 | `unawaited_futures`, `discarded_futures`, `cancel_subscriptions`, `close_sinks`, `unnecessary_this` and `avoid_dynamic_calls` are enabled | `zorphy/test/release/analysis_options_baseline_test.dart` | DONE |
| 5 | `dart analyze --fatal-infos` is clean in all three packages | `dart analyze --fatal-infos` in `zorphy_annotation`, `zorphy`, `zorphy_migrator` | DONE |
