---
feature: 1567-list-sync-order
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1567: Shared-part list sync order

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | shared-part package graph enumerates `lib/` entries in deterministic POSIX-relative path order | #1567 | unit/integration | DONE | `zorphy/test/shared_part_builder/builder_core_support_test.dart` |
| A2 | Windows-style `\` paths convert to POSIX-relative package URIs instead of preserving backslashes | #1567 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_support_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | reverse-created fixture files are returned in path-sorted order through the real builder graph | #1567 | unit/integration | DONE | `zorphy/test/shared_part_builder/builder_core_support_test.dart` |
| N2 | `_posixRelative` normalizes Windows-style input through a test-facing helper | #1567 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_support_test.dart` |

## Out of scope

- A Windows-host end-to-end filesystem repro; the helper unit test covers Windows-style strings on Linux.
- Changes outside `builder_core_support.dart`'s deterministic enumeration/POSIX conversion logic.

## Verification commands

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_support_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
