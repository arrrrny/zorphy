# TDD Test List — 1551: Map keys deep in equality.dart to align with deepHash

Feature: `ZorphyCollections.equals` compares maps whose keys are collections
(`{[1]: 'a'}` vs `{[1]: 'a'}`) by deep key matching, keeping the O(1)
`containsKey` fast path for scalar keys and falling back to a symmetric
consumed-index deep key scan for non-scalar keys, so deep keys compare equal
and the `==`/`hashCode` contract holds (including swapped-order duplicates).
RED evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Maps with list keys compare equal when the keys deep-equal | `zorphy_annotation/test/equality_test.dart` | COMPLETE |
| 2 | Maps with map keys compare equal when the keys deep-equal | `zorphy_annotation/test/equality_test.dart` | COMPLETE |
| 3 | Nested collection keys (map keyed by map keyed by list) compare equal | `zorphy_annotation/test/equality_test.dart` | COMPLETE |
| 4 | A map mixing scalar and collection keys matches correctly; scalar fast path and negative controls stay green | `zorphy_annotation/test/equality_test.dart` | COMPLETE |
| 5 | Duplicate deep-equal distinct keys in swapped order compare equal (regression) | `zorphy_annotation/test/equality_test.dart` | COMPLETE |
| 6 | Set-equality and query-filter callers stay green; the zorphy runtime caller is green | `zorphy_annotation/test/set_equality_materialization_test.dart`, `zorphy_annotation/test/query/filter_test.dart`, `zorphy/test/runtime/equality_evaluated_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: cycle 1 RED (4 failures on `origin/master`) → GREEN
(+42); cycle 3 (duplicate deep-equal distinct keys, review finding on #1612)
RED (+42 -1) → GREEN (+43), with the consumed-once and equivalence-soundness
argument recorded.

## Not in this PR (named, not silently dropped)

- Full-suite run — deferred to the merge gate; the cycle-log records the
  sliced runs, clean analyze/format, and the stash-compared zorphy analyze
  baseline (unchanged by this fix).