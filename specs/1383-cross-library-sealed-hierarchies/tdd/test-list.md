feature: 1383-cross-library-sealed-hierarchies
branch: fix/issue-1383
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
planned_at: 1383
updated_at: 1383
suite_baseline: green
---
# Test List — 1383: cross-library sealed hierarchies compile under Dart 3

Backfilled from `tdd/cycle-log.md` (issue #1383). The fix emits a
cross-library parent as `abstract base` (not `final`) with an unnamed
constructor, keeps per-part emission locality, and uses the `builder_core.dart`
reverse-import closure so cross-library leaves resolve. Exercised by the hermetic
probe that provisions the example fixture and asserts the generated hierarchy.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | cross-library parent emitted as `abstract base` with unnamed ctor, compiles under Dart 3 | SC-001 | generation | DONE | `zorphy/test/generation/issue_278_cross_library_base_merge_test.dart` |
| A2 | per-part emission locality — each part references only its own library's nodes | SC-002 | generation | DONE | `zorphy/test/generation/issue_278_cross_library_base_merge_test.dart` |
| A3 | reverse-import closure fixes cross-library leaf-ness | SC-003 | generation | DONE | `zorphy/test/generation/issue_278_cross_library_base_merge_test.dart` |
| A4 | regenerated example analyzes clean (`dart analyze --fatal-infos lib/crosslib`) | SC-004 | example | DONE | example `analyze` job