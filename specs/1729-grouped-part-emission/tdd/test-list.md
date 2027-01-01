---
feature: 1729-grouped-part-emission
loop: outside-in
spec_criteria: 3
suite_baseline: green
---
# TDD Test List — 1729: grouped-part emission fixes applied to #1730

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | The grouped-part plan splits only when a sealed family/bucket exceeds the cap; otherwise it holds one colocated part (F1 split trigger — no more split on total-over-cap) | #1729 | unit | DONE | `zorphy/test/shared_part_builder/grouped_parts_test.dart` |
| A2 | Grouped part outputs are declared (up to a fail-closed bound) so build_runner accepts the writes instead of throwing `UnexpectedOutputException` | #1729 | integration | DONE | `zorphy/test/shared_part_builder/builder_core_build_test.dart`, `zorphy/test/builder_test.dart` |
| A3 | New/changed paired tests + mutation-scope registration + corrected docs ship in the same PR (builder option validation, grouped dispatch, directive validation, threshold forwarding) | #1729 | unit | DONE | `zorphy/test/builder_test.dart`, `zorphy/test/shared_part_builder_test.dart`, `zorphy/test/shared_part_builder/builder_core_build_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `planGroupedParts` holds one part when every family is under the cap even if the total crosses it (F1 boundary: total over cap, every family under cap, single directive → single part, byte-identical to the disabled-threshold build) | #1729 | unit | DONE | `zorphy/test/shared_part_builder/grouped_parts_test.dart` |
| N2 | Grouped outputs are declared up to a bound with a fail-closed cap (`kMaxGroupedParts = 64`) so a plan beyond the bound errors instead of writing an undeclared output | #1729 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_build_test.dart` |
| N3 | Builder option validation rejects unknown keys / malformed thresholds and forwards the threshold through `zorphyBuilder` | #1729 | unit | DONE | `zorphy/test/builder_test.dart` |
| N4 | `groupedPartThresholdFromOptions` cases + entrypoint forwarding | #1729 | unit | DONE | `zorphy/test/shared_part_builder_test.dart` |
| N5 | Grouped dispatch and directive-validation paths | #1729 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_build_test.dart` |

## Out of scope

- The full suite; the merge gate owns the complete run.
- Any re-design of the planner; the fix is the minimal split-trigger change
  plus the undeclared-output declaration.

## Verification commands

- `cd zorphy && dart test -j 2 test/shared_part_builder/grouped_parts_test.dart`
- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_build_test.dart`
- `cd zorphy && dart test -j 2 test/builder_test.dart`
- `cd zorphy && dart test -j 2 test/shared_part_builder_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`