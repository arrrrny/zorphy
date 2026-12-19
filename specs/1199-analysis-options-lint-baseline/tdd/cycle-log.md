# Cycle Log — 1199: one A+ lint baseline across the three packages

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-19. Issue: arrrrny/zorphy#1199.

---

## Cycle 1 — the A+ lint baseline is one contract across the three packages

**Test-first step.** Added
`zorphy/test/release/analysis_options_baseline_test.dart` BEFORE changing the
three `analysis_options.yaml` files. For each of `zorphy_annotation`, `zorphy`
and `zorphy_migrator` it asserts the `include: package:lints/recommended.yaml`
line, the `dead_code` / `unused_import` / `unused_local_variable` error
promotions, the strict language flags, and the presence of
`unawaited_futures`, `discarded_futures`, `cancel_subscriptions`,
`close_sinks`, `unnecessary_this` and `avoid_dynamic_calls` in the linter
rules.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/release/analysis_options_baseline_test.dart`
  → `00:00 +3 -9: Some tests failed.`
  - `Expected: 'package:lints/recommended.yaml'` / `Actual: <null>` (the
    `include` line was absent from every one of the three files).
  - `Expected: 'error'` / `Actual: <null>` for the three promoted diagnostics.
  - `Expected: contains all of ['unawaited_futures', 'discarded_futures',
    'cancel_subscriptions', 'close_sinks', ...]` for the lifecycle rules.

**GREEN step.** Updated `analysis_options.yaml` in all three packages
(`include: package:lints/recommended.yaml`, the three `analyzer.errors`
promotions, the five lifecycle rules) and added `lints: ^6.1.0` as a
dev-dependency to each package. Then fixed every finding the new baseline
surfaced (`dart fix --apply` plus the manual residue) and documented the
`avoid_dynamic_calls` retirement milestone in
`zorphy_annotation/lib/src/archetype_bases.dart`.

- `cd zorphy && dart test -j 2 test/release/analysis_options_baseline_test.dart`
  → `00:00 +12: All tests passed!`
- `dart analyze --fatal-infos` in each package → `No issues found!`
