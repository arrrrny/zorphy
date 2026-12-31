# TDD Cycle Log — 1589: hoist field.get(instance) & index large ZorphyIn candidate sets

Scope: `zorphy_annotation/lib/src/zorphy_predicates_operators.dart`
(`ZorphyIn`, lines 46–101; `matches` at 78) and its mirrored asserting test
`zorphy_annotation/test/zorphy_predicates_operators_test.dart`.

`ZorphyIn.matches` invoked `field.get(instance)` once per candidate inside
`values.any(...)` instead of once per entity, and scanned linearly even for
large scalar sets. The fix hoists `field.get(instance)` into a single `actual`
and, for candidate lists longer than 8, caches a scalar `Set` index for O(1)
membership; collection candidates (`List`/`Map`/`Set`) stay on the
deep-equality path via `ZorphyCollections.equals`. Lists of 8 or fewer keep
the original linear scan unchanged.

## Cycle 1 — RED: field.get invoked per candidate, not once

The new counting-getter tests fail on unfixed code for the issue's exact
reason: `field.get` is called once per candidate (short-circuiting at the
matching candidate), so the "exactly once" assertion fails.

**RED evidence (commands run, output excerpted):**

- `dart test -j 2 test/zorphy_predicates_operators_test.dart` → `00:00 +4 -2: Some tests failed.`

```
00:00 +4 -1: ZorphyIn invokes field.get exactly once on a large scalar list (issue #1589) [E]
  Expected: <1>
    Actual: <8>
  field.get must be invoked exactly once per matches call (AC1)
...
00:00 +4 -2: ZorphyIn invokes field.get exactly once when the large scalar list misses (issue #1589) [E]
  Expected: <1>
    Actual: <20>
  field.get must be invoked exactly once per matches call (AC1)
```

The two large-collection/mixed guards pass on unfixed code (they pin the
deep-equality behaviour the fix must preserve).

## Cycle 2 — GREEN: single get, O(1) scalar index, deep equality preserved

`ZorphyIn.matches` now hoists `final actual = field.get(instance);` and, when
`values.length > 8`, uses a cached scalar `Set` for O(1) membership while
routing collection candidates through `ZorphyCollections.equals`. Small lists
(≤ 8) take the original linear path unchanged.

- `dart test -j 2 test/zorphy_predicates_operators_test.dart` → `00:00 +10: All tests passed!`
  (the two former RED discriminators now report get count 1; the four
  collection/mixed guards pass, including large all-Map and all-Set lists
  whose deep-equal non-identical targets survive).
- `dart analyze --fatal-warnings` (whole `zorphy_annotation` package) →
  `No issues found!`
- `dart format --output=none --set-exit-if-changed` on both touched paths →
  clean.

Mutation-scope note (`zorphy/mutation-scope.xml` lists this file): the new
tests kill the behaviour-changing mutants — hoist removal (get-count 8/20),
naive `toSet()` dropping collection deep-equality (large all-Map/all-Set/
List guards), and an inverted collection guard (the deep-equality guards).
Surviving mutants are behaviourally equivalent perf accelerations (Set vs
linear, the `> 8` boundary, a removed early-false that still deep-falls
through) — same results, so no behavioural test can distinguish them, per the
equivalent-mutant rule.