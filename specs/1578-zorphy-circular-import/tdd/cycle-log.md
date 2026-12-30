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
extensions (`ZorphyFieldPredicatesX` + the four relocated comparable/nullable/
bool/string extensions) and dropping the reverse import in
`zorphy_field.dart`, the same command reports:

→ `00:00 +2 -0: All tests passed!`

Blast-radius slice after the fix (all green, `dart analyze --fatal-warnings`
clean on `zorphy_annotation`, `0 errors/warnings` on `zorphy` and
`zorphy_migrator`):

- `dart test -j 2 test/zorphy_field_import_cycle_test.dart test/zorphy_field_test.dart test/zorphy_query_predicates_test.dart test/api_summary_golden_test.dart` → `94 passed`
- `dart test -j 2 test/query/compare_test.dart test/query/sort_test.dart test/lens_test.dart test/zorphy_predicates_operators_test.dart test/zorphy_predicates_combinators_test.dart` → `38 passed`
- `tool/api_summary_regenerate.sh` → `api.txt` diff is exactly the relocation
  (9 methods `ZorphyField` → `ZorphyFieldPredicatesX`, secondary barrel
  `zorphy.dart` re-export); the golden test passes.