---
feature: 811-set-equals-single-materialization
branch: perf/811-set-equals-single-materialization
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
planned_at: 9e41026
updated_at: 9e41026
suite_baseline: green
---
# Test List — 811: one materialization per set comparison

Behaviour under change: `ZorphyCollections.equals` for two `Set`s builds its
indexable view of the right-hand side ONCE per comparison, and its answer is
unchanged for every input.

## Outer loop: acceptance behaviours

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | A comparison materializes the right-hand set exactly once, however many elements take the deep scan | SC-1 | unit | DONE | `zorphy_annotation/test/set_equality_materialization_test.dart` (`three unmatcheable elements…`, `the worst case for the scan…`) |
| A2 | An equal-size set with one differing member still materializes once and answers false | SC-2 | unit | DONE | same file (`a mismatched set of equal size…`) |
| A3 | A size mismatch short-circuits without materializing anything | SC-3 | unit | DONE | same file (`a size mismatch short-circuits…`) |
| A4 | The verdict is unchanged: order-independent membership, one-member differences caught in both directions, two deep-equal members consuming two candidates | SC-4 | unit | DONE | same file (`the scan it drives stays correct` group) |

## Driven by the change, not by the spec

| behavior | test |
|----------|------|
| The deep-equality contract the scan serves (#608) | `zorphy_annotation/test/equality_test.dart` (18 tests) |
| The mutation kill suite and the production-composer wire round trip | `zorphy/test/runtime/equality_evaluated_test.dart`, `zorphy/test/generation/nested_collection_equality_test.dart` (29 tests) |

## RED evidence

`tdd/cycle-log.md`: the counting-set probe reporting 3 and 200 materializations
against the expected 1, and the corrected size-mismatch case that pins the
short-circuit at 0.

## Out of scope

- The remaining O(n²) worst case of the first-match scan. Bounded by the small
  sets value fields hold; recorded on the function's doc comment rather than
  replaced with an unordered deep hash index.
