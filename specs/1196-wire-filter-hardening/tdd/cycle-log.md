# TDD Cycle Log — 1196: harden the query predicate wire decoder

Source: `zorphy_annotation/lib/src/zorphy_query_predicates.dart`
Tests: `zorphy_annotation/test/zorphy_query_predicates_test.dart`
(all commands run from `zorphy_annotation/`)

---

## Cycle 1 — malformed wire types are `FormatException`, never `TypeError`

**RED evidence:**

- `dart test -j 2 --reporter expanded test/zorphy_query_predicates_test.dart`
  → `00:00 +0 -1: fromWire validates wire types a non-string op (int) is a FormatException [E]`
  - `Expected: throws <Instance of 'FormatException'>`
  - `Which: threw _TypeError:<type 'int' is not a subtype of type 'String?' in type cast>`
- the same run's map-entry case:
  `Which: threw _TypeError:<type 'int' is not a subtype of type 'Map<dynamic, dynamic>' in type cast>`

**GREEN step.** `op` / `field` are read through `_stringOrNull` and every child
map through `_expectStringKeyedMap`, which validate with `is` checks and throw
`_badWire` (a `FormatException`) naming the offending path.

**GREEN evidence:**

- `dart test -j 2 test/zorphy_query_predicates_test.dart`
  → `00:00 +14: All tests passed!`

---

## Cycle 2 — recursion is bounded by `maxDepth`

**RED evidence:**

- `dart test -j 2 --reporter expanded test/zorphy_query_predicates_test.dart`
  → `00:00 +14 -2: Some tests failed.`
  - a 65-level `not` chain: `Which: returned <Instance of 'ZorphyNot<Item>'>`
    (no bound at all)
  - a self-referential `not` wire: `Which: threw StackOverflowError:<Stack Overflow>`
- after adding the explicit-bound tests:
  `test/zorphy_query_predicates_test.dart:69:7: Error: No named parameter with the name 'maxDepth'.`

**GREEN step.** `fromWire` takes `int maxDepth = zorphyWireMaxDepth` (the shared
constant from `archetype_bases.dart`) and descends through `_fromWire`, which
rejects depth > `maxDepth` with a `FormatException`; each `and`/`or` element,
`not` operand and `nested` filter costs one level.

**GREEN evidence:**

- `dart test -j 2 test/zorphy_query_predicates_test.dart`
  → `00:00 +19: All tests passed!`

---

## Cycle 3 — the public wire API carries `Object?`, not `dynamic`

**RED evidence:**

- `dart test -j 2 test/zorphy_query_predicates_test.dart test/api_summary_golden_test.dart`
  → `00:21 +19 -1: test/api_summary_golden_test.dart: the committed api.txt is the API this tree generates [E]`
  - `api.txt does not match the public API this tree generates.`

**GREEN step.** Every `Map<String, dynamic>` became `Map<String, Object?>`,
every `ZorphyFilter<dynamic>` (the `resolveNested` callback and
`ZorphyNested.filter`) became `ZorphyFilter<Object?>`, and `api.txt` was
regenerated with `tool/api_summary_regenerate.sh`.

**GREEN evidence:**

- `dart test -j 2 test/zorphy_query_predicates_test.dart test/api_summary_golden_test.dart`
  → `00:16 +21: All tests passed!`

---

## Final verification

- `dart analyze --fatal-infos lib/src/zorphy_query_predicates.dart test/zorphy_query_predicates_test.dart`
  → `No issues found!`
- touched slice (`zorphy_field_test.dart`, `zorphy_nested_filter_test.dart`,
  `zorphy_query_predicates_test.dart`, `api_summary_golden_test.dart`)
  → `00:23 +84: All tests passed!`
- full package suite: `dart test -j 2` → `00:20 +299: All tests passed!`

---

## Cycle 4 (review fixes on #1205) — the depth budget crosses a `nested` boundary

**RED evidence:**

- `dart test -j 2 --reporter expanded test/zorphy_query_predicates_test.dart`
  → `00:00 +20 -2: Some tests failed.`
  - a self-referential `nested` wire decoded by a resolver that resolves the
    same pointers:
    `Which: threw StackOverflowError:<Stack Overflow>`
  - a nested wire of depth 3 with `maxDepth: 3`:
    `Expected: throws <Instance of 'FormatException'>` /
    `Actual: <Closure: () => ZorphyFilter<Item>>` /
    `Which: returned <Instance of 'ZorphyNested<Item, Object?>>'`
  - a negative `maxDepth` had no test at all, so the `< 0` guard was
    unverified.

**GREEN step.** The `nested` case of `_fromWire` validates the inner wire with
`_checkNestedWire(inner, maxDepth - depth - 1)` before handing it to
`resolveNested`: an iterative walk (it does not recurse) rejects a wire deeper
than the remaining budget or cyclic (a back edge on the current path). The
public signatures are unchanged; `resolveNested` still applies its own bound
when it decodes the nested type.

**GREEN evidence:**

- `dart test -j 2 test/zorphy_query_predicates_test.dart`
  → `00:00 +22: All tests passed!`
- `dart analyze --fatal-infos lib/src/zorphy_query_predicates.dart test/zorphy_query_predicates_test.dart`
  → `No issues found!`
- touched slice (`zorphy_query_predicates_test.dart`, `zorphy_nested_filter_test.dart`,
  `zorphy_field_test.dart`, `api_summary_golden_test.dart`)
  → `00:21 +87: All tests passed!`

---

## zorphy#1371 — split zorphy_query_predicates.dart (674 LOC) into <=450-LOC parts

**RED evidence:**

- `cd zorphy_annotation && dart test test/lib_size_guard_test.dart -j 2`
  → `00:00 +0 -1: Some tests failed.` against the pre-split tree:
  - `no hand-written file under zorphy_annotation/lib/ exceeds 600 LOC` —
    `Expected: empty` / `Actual: ['src/zorphy_query_predicates.dart (674 LOC)']`

**GREEN step.** Split the single 674-LOC library into the library entry
`zorphy_query_predicates.dart` (262 LOC — `ZorphyFilter` + the wire decoder and
depth/cycle guards) and two cohesive part files: `zorphy_predicates_operators.dart`
(207 LOC — the atomic operator classes) and `zorphy_predicates_combinators.dart`
(221 LOC — `ZorphyAnd`/`ZorphyOr`/`ZorphyNot`/`ZorphyNested`, `ZorphySort`,
`ZorphyKeySort`). Public symbols, the `api.txt` golden and every existing test
are unchanged; the split is a pure move. Each new part carries a mirrored
asserting test (pairing gate, AGENTS.md §3.9).

**GREEN evidence:**

- `cd zorphy_annotation && dart test test/lib_size_guard_test.dart -j 2`
  → `All tests passed!`
- `cd zorphy_annotation && dart test -j 2 test/zorphy_predicates_operators_test.dart test/zorphy_predicates_combinators_test.dart test/zorphy_query_predicates_test.dart test/zorphy_key_sort_test.dart test/zorphy_nested_filter_test.dart test/lib_size_guard_test.dart`
  → `00:01 +49: All tests passed!`
- `dart analyze --fatal-infos` on the 3 lib files + 2 new pair tests + the guard
  → `No issues found!`
- `cd zorphy_annotation && dart test test/api_summary_golden_test.dart -j 2`
  → `All tests passed!` (api.txt unchanged)
