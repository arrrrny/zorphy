# TDD Cycle Log — 1549: prevent O(2^64) DAG CPU DoS in ZorphyFilter._checkNestedWire

Source: `zorphy_annotation/lib/src/zorphy_query_predicates.dart` (`_checkNestedWire`)
Tests: `zorphy_annotation/test/zorphy_query_predicates_test.dart` (new `fromWire linearizes shared DAGs (issue #1549)` group)
(all commands run from `zorphy_annotation/`)

## Cycle 1 — **RED evidence**: the shared depth-64 diamond does not finish on the unfixed tree

Command (unfixed tree, before any lib change; the red test was committed separately):
```
dart test -j 2 test/zorphy_query_predicates_test.dart --plain-name "depth-64 diamond"
```
→ `00:14 +0 -1: ... a shared depth-64 diamond DAG validates in linear time, not O(2^64) [E]`
→   Expected: 'done'
→     Actual: 'TIMEOUT'
→   the pre-walk did not finish a depth-64 diamond in 10s — the O(2^64) blowup is still present (unfixed)
→ `00:14 +0 -1: Some tests failed.`

The pre-walk is synchronous, so a per-test `Timeout` cannot interrupt it (it blocks the
event loop); the test runs the decode in a worker `Isolate` with a 10s bound and kills it,
so the red is a clean failure, not a hung run.

Growth-curve probe (scratch, since deleted) on the same unfixed tree — pre-walk time vs
diamond depth, confirming O(2^n) (≈4× per +2 depth):
```
dart test -j 2 test/zz_probe_1549_depth_test.dart
→ depth=16 ms=477
→ depth=18 ms=957
→ depth=20 ms=3492
→ depth=22 ms=14544
→ depth=24 ms=58232
```

## Fix

`_checkNestedWire` now keeps a `visited` set of fully-validated nodes and skips a
re-encountered node instead of re-walking its subtree (the leave marker adds the node to
`visited`); the cycle check is preserved (`onPath.contains` → throw, identical behavior to
the old `!onPath.add`), and the depth check still runs first. The existing default
`Set`/`Map` constructions are kept: in Dart a `Map`-keyed `Set`/`Map` is already
identity-based (`Map` does not override `==`), so the issue's `.identity()` modifiers would
be unobservable no-ops — adding them would create unkillable equivalent mutants under the
repo's rule 8 (HARD), so they are omitted. The `views` key type stays `Object` (not
`Map<String, Object?>`) because the #1444 untyped-`Map` normalization caches by the original
untyped map; narrowing the key type would drop that.

## Cycle 2 — GREEN: the fix lands; every acceptance item is covered

Commands + results:
```
dart test -j 2 test/zorphy_query_predicates_test.dart
→ 00:00 +29: All tests passed!            (incl. the depth-64 diamond now completing in ms)

dart test -j 2 test/zorphy_query_predicates_test.dart test/zorphy_nested_filter_test.dart test/zorphy_predicates_combinators_test.dart test/zorphy_predicates_operators_test.dart
→ 00:02 +51: All tests passed!            (the slice: touched mirror + nested-filter + combinators + operators)

dart analyze --fatal-warnings
→ No issues found!

dart format --output=none --set-exit-if-changed <the two touched paths>
→ clean (exit 0)
```

## Mutation verification (file is in `zorphy/mutation-scope.xml`)

The changed lines are the `visited` short-circuit and its `visited.add` on the leave
marker. Removing/ignoring either makes a shared diamond re-traverse → the depth-64 test
fails (worker does not finish in 10s) → those mutants are killed by the new regression
test. The untouched branches (depth, cycle, `_wireChildren`, `views`) are covered by the
existing cycle/depth tests and the #1444 shared-sibling test. The full scoped sweep for
this file is the merge gate's job (forklift#1184); this implement task runs the §5 slice
plus the assertion-coverage verification per the brief's "or" clause.