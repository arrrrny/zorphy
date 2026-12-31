# TDD Test List — 1551: deep map key equality in `ZorphyCollections.equals`

Feature: `ZorphyCollections.equals` returns `true` for maps whose keys are
collections (`{[1]: 'a'}` vs `{[1]: 'a'}`) by falling back to symmetric
consumed-index deep key matching for non-scalar keys, mirroring `_setEqualsIn`,
while keeping the O(1) `containsKey` fast path for scalar keys. Fixes the
equals/hashCode contract violation against `_deepHashValue` (#1551).

Backfilled from `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Maps with collection keys compare equal by deep key matching (`{[1]: 'a'}` == `{[1]: 'a'}`) | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |
| 2 | The same deep map-key equality holds on the annotation side (`ZorphyCollections.equals`) | `zorphy_annotation/test/equality_test.dart` | DONE |
| 3 | Scalar keys still take the fast path and compare equal/unequal correctly | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the RED deep-key cycle and the
symmetric consumed-index fix.

## Verification commands

- Single test: `dart test -n "<name>" <file>` (from the owning package)