# Cycle Log — 1564: guard cross-type enum comparison in ZorphySort / ZorphyKeySort

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-30. Issue: arrrrny/zorphy#1564.

---

## Cycle 1 — cross-type enums must not be ordered by `.index` (G17)

**Bug.** `ZorphySort.compare` (`zorphy_annotation/lib/src/zorphy_predicates_combinators.dart:152`)
and `ZorphyKeySort.compare` (`:210`) compared any two `Enum` operands with
`valA.index.compareTo(valB.index)` and no `runtimeType` guard, so values from two
different enum types were silently ordered by ordinal. Same-type enums were
correct.

**Test-first step.** Wrote the regression cases in the paired test
`zorphy_annotation/test/zorphy_predicates_combinators_test.dart` BEFORE any
production change, using `ItemFields.mixed` (`ZorphyField<Item, Object?>`) so the
field can hold enums of two different runtime types (`_Alpha`, `_BGamma`):

- cross-type operands (`_Alpha.beta` index 1 vs `_BGamma.gamma` index 0) must
  tie at `0` (no ordering), consistent with the file's mismatched-`Comparable`
  contract;
- same-type operands must still order by declaration index (guards against an
  over-fix).

**RED evidence (command run, output excerpted — buggy lib at the RED commit):**

- `cd zorphy_annotation && dart test test/zorphy_predicates_combinators_test.dart`
  → `00:00 +10 -2: Some tests failed.`
  - `combinators part: ZorphySort does not order distinct Enum types by .index (issue #1564) [E]`
    `Expected: <0>  Actual: <1>` (ordered by `.index`: beta=1 vs gamma=0)
  - `combinators part: ZorphyKeySort does not order distinct Enum types by .index (issue #1564) [E]`
    `Expected: <0>  Actual: <1>`

**GREEN step.** `zorphy_annotation/lib/src/zorphy_predicates_combinators.dart`:
added a shared `_compareSortValues(Enum a, Enum b)` helper that returns the
index comparison only when both operands share a `runtimeType` and `null`
("no ordering") otherwise; routed both `ZorphySort.compare` and
`ZorphyKeySort.compare` enum branches through it (dedupe per CQ10). Cross-type
enums now tie at `0`; same-type enums still order.

- `cd zorphy_annotation && dart test test/zorphy_predicates_combinators_test.dart`
  → `00:00 +12: All tests passed!`
- Slice (all files naming the changed symbols):
  `dart test -j 2 test/zorphy_predicates_combinators_test.dart test/zorphy_key_sort_test.dart test/zorphy_query_predicates_test.dart test/zorphy_field_test.dart test/query/compare_test.dart`
  → `00:01 +119: All tests passed!`
- `dart analyze --fatal-warnings` (package-wide) → `No issues found!`
- `dart format --output=none --set-exit-if-changed <touched files>` → clean.

**Scope note.** Only the two enum branches and one new private helper changed;
no public signature, no other branch, no generated file. Full suite deferred to
the merge gate (forklift#1184).