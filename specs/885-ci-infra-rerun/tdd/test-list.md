# Test List — 885: the CI self-heal passes, and the scanner they grade

Companion to `tdd/cycle-log.md` in this directory, which carries the RED→GREEN
evidence for both cycles. States: `pending → red → green → refactored`.

This branch is tooling: it changes a shell pass and ports one `lib/` fix that
its own mutation shards grade. The behaviors below are the ones a test asserts.

## Cycle 1 — `scripts/ci_infra_rerun.sh`

> **External evidence.** Recorded on the `fix/ci-infra-rerun` branch (tip
> `371a00b2`): neither the script nor `zorphy/test/release/ci_infra_rerun_test.dart`
> exists on this PR's branch, so the rows below are not reproducible from this
> checkout.

| ID | Behavior | Test file | State |
|----|----------|-----------|-------|
| A1 | A run whose sibling shard is still sweeping is counted, not filtered out of the census, and deferred rather than re-run | `zorphy/test/release/ci_infra_rerun_test.dart` | green |
| A2 | A rate-limited job log fails the pass (exit 2) instead of reading as a red with no infrastructure marker | `zorphy/test/release/ci_infra_rerun_test.dart` | green |
| A3 | An unreadable job log fails the pass the same way | `zorphy/test/release/ci_infra_rerun_test.dart` | green |
| A4 | The pre-existing decisions still hold: a shutdown is re-run, an ordinary cancellation is left alone, a capped job is left red, an attempt cap is a finding | `zorphy/test/release/ci_infra_rerun_test.dart` | green |

## Cycle 2 — `lib/src/merge/declaration_scanner.dart`

| ID | Behavior | Test file | State |
|----|----------|-----------|-------|
| B1 | A cursor that repeats or regresses is a `StateError`, so a dropped increment fails fast instead of hanging the sweep | `zorphy/test/runtime/declaration_scanner_survivors_test.dart` | green |
| B2 | A body line that closes the brace ends the declaration; a stray `}` does not shift the next one (the `depth == 0` reads) | `zorphy/test/runtime/declaration_scanner_survivors_test.dart` | green |
| B3 | A modifier-prefixed neighbour on a shared line is still a second declaration, with the redundant alternation removed | `zorphy/test/runtime/declaration_scanner_survivors_test.dart` | green |
| B4 | A `+`-led name is not a second declaration (`declaration_scanner_survivors_test.dart:388-390`), and the orchestrator's shared-line/injection cases still hold (`merge_orchestrator_test.dart`) | `zorphy/test/runtime/declaration_scanner_survivors_test.dart`, `zorphy/test/runtime/merge_orchestrator_test.dart` | green |
