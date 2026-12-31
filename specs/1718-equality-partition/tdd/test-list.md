feature: 1718-equality-partition
branch: feat/issue-1718
loop: n/a (pure move, no acceptance loop)
profile: .specify/memory/tdd-profile.md
spec_criteria: 0
planned_at: 683aba66
updated_at: 683aba66
suite_baseline: green
---
# Test List — 1718: partition zorphy_annotation equality.dart under the 160 slice

Behaviour-preserving pure move (issue #1718, PR #1723): partition the monolithic
`zorphy_annotation/lib/src/equality.dart` (180 mutants, over the 160 ideal slice
ceiling, #838) into a facade plus `equality/collections.dart`,
`equality/core.dart`, `equality/hash.dart`, and update the mutation scope/weights.
Public API and behaviour are unchanged (code-identical apart from the 3 `part` directives / headers). This is a refactor,
not a feature with acceptance criteria, so the rows are verification records rather
than a spec trace.

## Verification

| id | verification | traces | kind | state | test |
|----|----------|-------|------|-------|------|
| V1 | partition reassembles the pristine 492-line file code-identical apart from the 3 `part` directives / headers | #1718 | refactor | DONE | `zorphy_annotation/test/equality_test.dart` (46/46) |
| V2 | paired test green on the partition (no existing test was modified; three paired tests were added — collections/core/hash_test.dart — after the 43/31 counts were measured) | #1718 | refactor | DONE | `zorphy_annotation/test/equality_test.dart` |
| V3 | touched slice green (equality + patch_collections + set_equality_materialization + patch_wire) | #1718 | refactor | DONE | the slice tests under `zorphy_annotation/test/` |
| V4 | slice guard green: every part < 160 mutants (52/86/42 = 180) | #838, #1718 | gate | DONE | `zorphy/test/release/mutation_weights_inventory_test.dart` |
| V5 | mutation scope/ledger inventory green (parts registered in scope; the three parts removed from the swept ledger as they carry survivors, not zero — ungraded budget raised to 134 with written reason) | #1718, #440 | gate | DONE | `zorphy/test/mutation_scope_inventory_test.dart` |
| V6 | analyze clean on zorphy_annotation + zorphy | #1718 | gate | DONE | `dart analyze --fatal-warnings` |
| V7 | format clean on touched paths | #1718 | gate | DONE | `dart format --output=none --set-exit-if-changed` |
| V8 | mutation-detection neutral (43 -> 43 focused, 31 -> 31 broad): a pure move cannot change detection | #1718 | refactor | BASELINE | `specs/1718-equality-partition/tdd/cycle-log.md` |
