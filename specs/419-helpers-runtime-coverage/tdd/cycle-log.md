# TDD Cycle Log — Issue #419 (helpers.dart runtime mutation coverage)

Append-only evidence for the `lib/src/helpers.dart` change carried by
`feat/issue-419`. Companion to the evaluated suite
`zorphy/test/runtime/helpers_evaluated_test.dart`.

---

## Cycle 1 — RED: evaluated suite fails against the pre-fix helpers

**Test-first step.** `zorphy/test/runtime/helpers_evaluated_test.dart` was
added before `lib/src/helpers.dart` was corrected. The suite asserts the
helpers' real behavior (spawn-free, part of the fast `test/runtime/` scope).

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/runtime/helpers_evaluated_test.dart`
  → `00:00 +48 -19: Some tests failed` against the pre-fix `helpers.dart`
  (merge-base `39f714c`); excerpt:
  - `helpers.replaceDollarTypesWithConcrete (evaluated, #419) preserves exact
    spacing of a spaced generic` — `Expected: 'Map<int , int>' Actual:
    'Map<int, int>'` (the `.trim()` calls destroyed the original spacing).
  - `... nested generic with inner spacing` — `Expected: 'Map<String,
    List<int , int>>' Actual: 'Map<String, List<int, int>>'`.
  - failing set: the spaced-generic and join-spacing cases across
    `replaceDollarTypesWithConcrete`, `... and 17 more`.

**GREEN step.** Corrected `replaceDollarTypesWithConcrete` in
`zorphy/lib/src/helpers.dart`: fixed the double-negation generic guard
(`!(firstBracket != -1)` → `firstBracket != -1`) so the generic branch
actually executes, dropped the `.trim()` calls so original argument spacing
survives, and changed `.join(', ')` to `.join(',')` so no space is inserted
where the input had none.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/runtime/helpers_evaluated_test.dart`
  → `00:00 +67: All tests passed!` (the `-19` failures gone).
- `dart analyze --fatal-infos lib/src/helpers.dart
  test/runtime/helpers_evaluated_test.dart` → `No issues found!`
- `dart format --output=none --set-exit-if-changed` clean at the fixed point.

## Cycle 2 — no-regression sweep

- `cd zorphy && dart test -j 2 test/runtime/` — full runtime suite green
  (zero process spawns), the evaluated helpers suite included.
- `dart analyze` / `dart format` clean on the touched files.

## Cycle 3 — kill the remaining built-in mutants

**RED evidence**

- `dart run mutation_test -o <report-dir> -f all helpers_mutation.xml`
  → `FAILED: 2/170 (1.18%) mutations were not detected!`
- The remaining bracket-depth mutants changed nested comma splitting:
  `bracketDepth == 0` was mutated to `bracketDepth != 0` and
  `!(bracketDepth == 0)`.

**GREEN evidence**

- Refactored nested comma handling to an explicit `switch (bracketDepth)`
  instead of a bracket-depth comparison.
- Simplified List/Map Zorphy collection detection to remove redundant prefix
  checks already guaranteed by the collection regex match.
- Strengthened `helpers_evaluated_test.dart` for interface declaration order,
  nested generics, malformed List/Map inputs, and exact patch method blocks.
- Final no-exclusion mutation run:
  `dart run mutation_test -o <report-dir> -f all helpers_mutation.xml`
  → **166/166 mutations killed, 0 survivors, rating A**.
- Full runtime scope:
  `dart test -j 2 test/runtime/` → **376 tests passed**.
