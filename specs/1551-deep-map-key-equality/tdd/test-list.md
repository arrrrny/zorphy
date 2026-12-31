---
feature: 1551-deep-map-key-equality
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1551: Map keys deep in `equality.dart` to align with `deepHash`

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | maps whose keys are collections (`List`, `Map`, nested, mixed with scalars) compare equal when their keys deep-equal, aligning `equals` with `deepHash` | #1551 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
| R2 | duplicate deep-equal but distinct non-scalar keys in swapped order compare equal — the match tries each free candidate before giving up | #1551 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | scalar-key maps keep the O(1) `containsKey` fast path and bounded linear comparison (no O(N^2) regression) | #1551 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
| N2 | set-equality and query-filter callers stay green over the new deep map-key comparison | #1551 | unit | DONE | `zorphy_annotation/test/set_equality_materialization_test.dart`, `zorphy_annotation/test/query/filter_test.dart` |
| N3 | the runtime `equality_evaluated` cardinality/order assertions stay green with the gated deep comparison | #1551 | unit | DONE | `zorphy/test/runtime/equality_evaluated_test.dart` |
