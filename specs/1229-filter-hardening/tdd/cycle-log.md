# TDD Cycle Log — 1229: harden `Filter.matches`

Source: `zorphy_annotation/lib/src/query/filter.dart`
Tests: `zorphy_annotation/test/query/filter_test.dart`
(all commands run from `zorphy_annotation/`)

---

## Cycle 1 — getter-less fields, mismatched comparables, shallow collections

**RED evidence:**

- `dart test -j 2 --reporter expanded test/query/filter_test.dart`
  → `00:00 +8 -8: Some tests failed.`
  - getter-less field through `Eq`:
    `Expected: throws <Instance of 'StateError'> with message: contains 'missing'`
    / `Which: threw _TypeError:<Null check operator used on a null value>`
  - `Gt` with `int` against `String`:
    `type 'String' is not a subtype of type 'num' of 'other'`
  - `Gt` with `String` against `num`:
    `type 'int' is not a subtype of type 'String' of 'other'`
  - `Gt` with `DateTime` against `num`:
    `type 'int' is not a subtype of type 'DateTime' of 'other'`
  - `Eq` on two equal-content list instances: `Expected: true` / `Actual: <false>`
  - `Neq` on two equal-content list instances: `Expected: false` / `Actual: <true>`
  - `InList` on an equal-content list: `Expected: true` / `Actual: <false>`
  - `Eq` on maps whose keys differ but values match: `Expected: false` / `Actual: <true>`

**GREEN step.** `_readField` reads a descriptor's getter and throws a
`StateError` naming `field.name` when it is absent; `_compare` returns null
unless the operands share a runtime type or are both `num`; `_deepEquals`
compares `List`/`Map`/`Set` structurally (with an `identical` fast path);
`Eq`, `Neq` and `InList` use it, and every `toJson` returns
`Map<String, Object?>`.

**GREEN evidence:**

- `dart test -j 2 test/query/filter_test.dart` → `00:00 +16: All tests passed!`
- `dart analyze --fatal-infos lib/src/query/filter.dart test/query/filter_test.dart`
  → `No issues found!`

---

## Cycle 2 — review findings: getter-less Nested/Has, NaN scalars, cycles, memoization, Comparable subclasses, deep Contains

**RED evidence:**

- `dart test -j 2 --reporter expanded -n 'Nested and Has|Comparable subclass|cyclic|Contains compares|NaN keeps' test/query/filter_test.dart`
  → `00:00 +0 -6: Some tests failed.`
  - getter-less field through `Nested`/`Has`:
    `Expected: throws <Instance of 'StateError'> with message: contains 'missing'`
    / `Which: threw _TypeError:<Null check operator used on a null value>`
  - `Gt` with a `Comparable` subclass against its base:
    `Expected: true` / `Actual: <false>`
  - independently built cyclic `List`/`Map`/`Set`: `Stack Overflow`
  - a cyclic mismatch: `Stack Overflow`
  - `Contains` on a nested collection element: `Expected: true` / `Actual: <false>`
  - `Eq`/`InList` on identical `double.nan` scalars: `Expected: false` / `Actual: <true>`
- The shared-structure diamond is excluded from the RED run on purpose: before
  the fix it does not fail quickly, it performs 2^depth pair comparisons. It is
  the memoization guard and passes in the GREEN step.

**GREEN step.** `_deepEquals` recurses through `_deepCollectionEquals`, which
tracks the pairs on the current path (a re-entered pair is assumed equal, so
independently built cycles terminate) and memoizes decided pairs (shared
subtrees are compared once); scalars still reach Dart's `==`, so `NaN` stays
unequal to itself. `_compare` probes a cross-runtime-type `Comparable` call and
treats a rejected operand (`TypeError`) as incomparable. `Nested` and `Has`
read through `_readField`, and `Contains` compares `Iterable` elements with
`_deepEquals`.

**GREEN evidence:**

- `dart test -j 2 test/query/filter_test.dart` → `00:00 +23: All tests passed!`
- `dart analyze --fatal-infos lib/src/query/filter.dart test/query/filter_test.dart`
  → `No issues found!`
- `dart format --output=none --set-exit-if-changed lib/src/query/filter.dart test/query/filter_test.dart`
  → clean
- green slice (zorphy_annotation):
  `dart test -j 2 test/zorphy_query_predicates_test.dart test/zorphy_nested_filter_test.dart test/zorphy_field_test.dart test/api_summary_golden_test.dart`
  → `00:17 +88: All tests passed!`
- green slice (zorphy):
  `dart test -j 2 test/runtime/query_filter_evaluated_test.dart test/api/api_summary_golden_test.dart`
  → `00:42 +15: All tests passed!`
