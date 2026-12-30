# TDD cycle log — #1578 break the 2-file circular import SCC in zorphy_annotation

The defect: `zorphy_field.dart` imported `zorphy_query_predicates.dart` (for the
predicate builder methods on `ZorphyField` and the comparison/string
extensions in `zorphy_field/extensions_and_index.dart`) while that library
imported `zorphy_field.dart` (for the `ZorphyField` type) — a 2-node
strongly-connected component, the only import cycle in the monorepo.

## Cycle 1 — RED: the SCC is still present

The new regression test runs Tarjan over all three packages' `lib/` import and
export graphs and asserts zero cyclic components; it also asserts the public
API stays source-compatible through the barrel.

Command:

- `cd zorphy_annotation && dart test -j 2 test/zorphy_field_import_cycle_test.dart`

**RED evidence:**

→ `00:00 +1 -1: Some tests failed.`

The cycle test fails, finding the 2-node SCC:

```
zorphy_annotation/lib/src/zorphy_field.dart
zorphy_annotation/lib/src/zorphy_query_predicates.dart
```

(the source-compat test passes on the unfixed tree — the builders are reachable
through the barrel today; the cycle test is the red that names the defect)

## Cycle 1 — GREEN

After moving the predicate builders into `zorphy_query_predicates.dart` as
extensions and dropping the reverse import, the same command reports:

→ `00:00 +2 -0: All tests passed!`