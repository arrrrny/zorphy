# TDD Test List — 830: the set-equality `==` fast path consumes its match

Feature: `_setEquals` in `zorphy_annotation/lib/src/equality.dart` must spend
each member of `b` at most once, by whichever path found it — the `b.contains`
fast path and the deep scan share one ledger, so `equals` cannot answer `true` in
one argument order and `false` in the other. Companion to
`specs/830-set-equals-consumes-fast-path/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A member claimed by `==` is not free for an identity-distinct copy of its contents to deep-claim, so the asymmetric set pair answers `false` in both argument orders | `zorphy_annotation/test/equality_test.dart` | DONE |
| 2 | An identical member whose index an earlier copy already spent falls through instead of being re-claimed | `zorphy_annotation/test/equality_test.dart` | DONE |
| 3 | Two members of `b` that are all deep-equal answer `true`, with `_setHash` agreeing | `zorphy_annotation/test/equality_test.dart` | DONE |
| 4 | `consumed.add(exact)` is load-bearing: removing it fails case 2 while the positive twin still passes | `zorphy_annotation/test/equality_test.dart` | DONE |
| 5 | No regression: the deep-equality contract and the single-materialization suite stay green | `zorphy_annotation/test/equality_test.dart`, `zorphy_annotation/test/set_equality_materialization_test.dart` | DONE |

## Notes

- Cases 1 and 2 differ only in iteration order (identical member first vs the
  identity-distinct copy first), which is what makes case 2 the fall-through's
  own kill rather than a duplicate of case 1.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.
