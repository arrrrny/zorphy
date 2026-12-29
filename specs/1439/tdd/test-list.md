---
feature: 1439
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1439: package-graph closure, prefixed mock contracts, and paths/test-lib fixes

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a child reachable only through an export-only barrel is included in the hierarchy component (export-aware reverse closure), so the parent is not emitted as a finalized leaf | #1439 | unit | DONE | `zorphy/test/emission/issue_1439_crosslib_single_resolution_test.dart` |
| R2 | cross-library package-graph walks resolve paths and test-lib references consistently (unified #1383/#1399 walks, IR resolved once) | #1439 | unit | DONE | `zorphy/test/emission/issue_1439_paths_and_testlib_test.dart`, `zorphy/test/emission/shared_part_builder_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | foreign mock contracts preserve import prefixes (`asset:` root scheme guard) | #1439 | unit | DONE | `zorphy/test/emission/issue_1439_prefixed_mock_seed_test.dart` |
| N2 | the builder core's graph enumeration carries no dead null-check and keeps build path + IR cache behavior | #1439 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_test.dart` |
