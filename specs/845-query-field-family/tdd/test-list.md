---
feature: 845-query-field-family
branch: feat/issue-845
stack: dart
test_command: "cd zorphy_annotation && dart test test/zorphy_field_test.dart"
full_suite_command: "cd zorphy && dart test -j 2"
analyzer_command: "cd zorphy_annotation && dart analyze lib/src/zorphy_field.dart lib/src/zorphy_query_predicates.dart test/zorphy_field_test.dart"
status: done
---

# Test List — 845: the complete filter/sort family per scalar field kind

Every behavior traces to a requirement in the issue body (the requirement
document for this feature) and to the cycle recorded in `tdd/cycle-log.md`,
where the RED and GREEN commands and their outputs live. States:
`pending → red → green → refactored`.

Scope note (from the cycle log): the composite-key group (`Fields.key`), the
`@ZorphyIndex` hint and the generated contract-matrix rows are declared
upstream work and are **not** part of this list.

## Outer (family) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| A1 | `ZorphyField<T, String>` offers `oneOf(Set<String>)` so a hot listing query is a typed predicate, not a hand-written closure | issue design item 1 | green |
| A2 | `ZorphyField<T, int/double>` and their nullable siblings offer `inRange(lo, hi)` | issue acceptance matrix | green |
| A3 | `ZorphyField<T, bool>` offers `only(bool)` | issue acceptance matrix | green |
| A4 | Nullable scalars (`int?`, `String?`, …) offer `lessThan` / `lessOrEqual` / `greaterThan` / `greaterOrEqual` through `ZorphyNullableComparableFieldX`, which the `V extends Comparable<Object>` extension could never apply to | issue acceptance matrix, RED evidence | green |
| A5 | `asc({nullsFirst})` / `desc({nullsFirst})` exist on every field kind, and the wire key is emitted only when `nullsFirst` is `true` so the default two-key shape existing consumers read is unchanged | issue design item 2 | green |
| A6 | `ZorphySort.compare` honours `nullsFirst`, orders `bool` false-before-true and enums by declaration index | issue design item 2 | green |
| A7 | An ordering predicate never matches a `null` field value: `_cmp` answers *no ordering* rather than `0`, so an unset `nextRefreshAtMillis` is not "due now" | issue design item 2 | green |
| A8 | The `<Entity>Fields` goldens and decorator tests still compile against the widened `asc`/`desc` | regression | green |

## Inner (unit) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| U1 | The kind-matrix fixture (`Listing` + `ListingFields` over `String/int/double/bool/enum/int-millis/String?/int?`) exercises every family member | A1–A7 | green |
| U2 | Each family member's emitted predicate text is asserted against the fixture in `zorphy_annotation/test/zorphy_field_test.dart` | A1–A5 | green |
| U3 | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` asserts the same branches through the runtime sweep's kill set, so the mutants of both touched sources are covered | mutation kill set | green |

## Notes

- `test/annotations_test.dart` is red on `origin/master` too (it predates
  `schemaVersion` / `migrateWire` / `migrateWireName` on `ZorphyEntity`) and is
  unrelated to this change.
- The 100 % mutation verdict is the merge gate's, not a local claim: the local
  sweep was stopped after 56 of 108 mutants with no survivor reported, because
  the pair costs over an hour on this host. See the cycle log.
