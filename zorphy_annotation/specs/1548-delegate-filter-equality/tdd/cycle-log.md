# TDD Cycle Log — 1548: delegate filter collection equality to ZorroCollections.equals

Source: `zorphy_annotation/lib/src/query/filter.dart`
Tests: `zorphy_annotation/test/query/filter_test.dart` (the `#1548` group:
`cyclic and deep-nesting behavior (#1548)`)
PR: #1616 (head branch `fix/issue-1548`, head `0fc823710a509d9fa6bc67a21d3f10cb19f7e00e`)
(all commands run from `zorphy_annotation/`)

## Cycle 1 — **RED evidence**: the mask reproduces on the unfixed tree

The unfixed `filter.dart` (merge-base `4bb94211`, the pre-PR `lib` file) is
reversed into place with the PR's `filter_test.dart` — the new group asserts
the fixed semantics, which the old in-file `_deepEquals` could not honour
(cycles returned unconditional `true`, and there was no depth guard).

Command (unfixed tree, before any lib change):
```
dart test -j 2 --plain-name "cyclic and deep-nesting" test/query/filter_test.dart
```
→ `00:00 +1 -2: Some tests failed.` with:
```
00:00 +0 -1: cyclic and deep-nesting behavior (#1548) a 1-cycle compared to a 2-cycle is false (not a false positive) [E]
  Expected: false
    Actual: <true>
  1-cycle vs 2-cycle must be false

  package:matcher                    expect
  test/query/filter_test.dart 491:7  main.<fn>.<fn>

00:00 +0 -1: cyclic and deep-nesting behavior (#1548) deep nesting past zorphyWireMaxDepth is false and does not overflow [E]
  Expected: false
    Actual: <true>
  beyond zorphyWireMaxDepth the depth guard answers false, no StackOverflow

  package:matcher                    expect
  test/query/filter_test.dart 527:9  main.<fn>.<fn>

00:00 +0 -2: cyclic and deep-nesting behavior (#1548) deep nesting within zorphyWireMaxDepth still compares equal
00:00 +1 -2: Some tests failed.
```
(the two `#1548` masks: the old `_deepEquals` returned unconditional `true` on
cycle re-entry, and had no `zorphyWireMaxDepth` guard — the exact false-positives
the fix removes)

## Cycle 2 — GREEN: the delegation lands; every acceptance item is covered

The head `filter.dart` delegates collections to the hardened
`ZorroCollections.equals` (`lib/src/equality.dart`: cycle re-entry compares
minimal periods, memo keyed by `(pair, depth, generation)`) and `compare.dart`'s
`compareComparable` (issue #1444), with the depth guard at 64.

Command (head tree):
```
dart test -j 2 test/query/filter_test.dart
```
→ `00:00 +27: All tests passed!`
