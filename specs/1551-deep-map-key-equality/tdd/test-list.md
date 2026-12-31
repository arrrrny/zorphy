---
feature: 1551-deep-map-key-equality
branch: fix/issue-1551
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 9
planned_at: 0d5a650d
updated_at: 0d5a650d
suite_baseline: green
---
# Test List — 1551: Map keys deep in equality.dart to align with deepHash

Backfilled from `tdd/cycle-log.md` (issue #1551). `ZorphyCollections.equals`
returned `false` for maps whose keys are collections (`{[1]: 'a'}` vs
`{[1]: 'a'}`) because `_compareCollections` used the shallow `containsKey`
while `_deepHashValue` hashed those keys deeply — an equals/hashCode contract
violation. Fix: keep the O(1) `containsKey` fast path for scalar keys and fall
back to symmetric consumed-index deep key matching (mirroring `_setEqualsIn`)
for non-scalar keys.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | Maps with list keys compare equal when the keys deep-equal | DONE | `zorphy_annotation/test/equality_test.dart` |
| 2 | Maps with map keys compare equal when the keys deep-equal | DONE | `zorphy_annotation/test/equality_test.dart` |
| 3 | Nested collection keys (map keyed by map keyed by list) compare equal | DONE | `zorphy_annotation/test/equality_test.dart` |
| 4 | A map mixing scalar and collection keys matches correctly | DONE | `zorphy_annotation/test/equality_test.dart` |
| 5 | Negative controls stay green: scalar-key maps compare and hash correctly (fast path retained), large scalar-key maps compare equal in bounded time, list-keyed maps distinguish different keys, and a collection key is not confused with a scalar key | DONE | `zorphy_annotation/test/equality_test.dart` |

## Evidence

- `cd zorphy_annotation && dart test -j 2 test/equality_test.dart` → 4 red on the unfixed tree (`+38 -4`), 42 passed on the fix (`+42: All tests passed!`).
- Blast-radius slice: `test/equality_test.dart test/set_equality_materialization_test.dart query/filter_test.dart` → `+73: All tests passed!`; `zorphy` package caller `test/runtime/equality_evaluated_test.dart` → `+28: All tests passed!` (the 73 pre-existing analyze issues verified present with and without the change).