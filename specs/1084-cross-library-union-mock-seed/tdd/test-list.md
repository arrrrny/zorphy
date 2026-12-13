---
feature: 1084-cross-library-union-mock-seed
branch: fix/issue-1084
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 1
planned_at: 590618b2
updated_at: 886037ba
suite_baseline: green
---
# Test List — 1084: cross-library union root mock seeding

Backfilled from this spec's own cycle log. The defect: `MockFixtureEmitter`
decides a field is seedable through `knownContracts`, and
`ArchetypeComposer._mockContracts` built that set from `PolymorphicIr.roots`,
which the shared-part builder filters — so a union root declared in another
library was not a known contract and its fields seeded as unsupported.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | A union root declared in another library is a known mock contract, so its fields seed instead of reporting an unsupported type | DONE | `test/emission/issue_1084_cross_library_union_mock_seed_test.dart` |
| 2 | The same contract set drives the composer's unit-level decision, so the fix is pinned where the set is built and not only end to end | DONE | `test/emission/archetype_composer_test.dart` |
| 3 | The neighbouring seed paths keep working: hint-driven seeding and nested contracts still seed under the widened set | DONE | `test/emission/issue_1073_mock_hint_seed_test.dart` |
| 4 | A cross-library contract does not leak into the wire-capability matrix's fail-closed rows | DONE | `test/release/wire_capability_matrix_test.dart` |

## Evidence

- RED before the fix: the evaluated regression named in row 1 failed on the cross-library fixture.
- GREEN after: the four files above pass together, and `dart analyze lib` is clean.
