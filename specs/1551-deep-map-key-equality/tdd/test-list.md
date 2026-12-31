# TDD Test List — 1551: Map keys deep in equality.dart to align with deepHash

Feature: `ZorphyCollections.equals` returned `false` for maps whose keys are
collections (`{[1]: 'a'}` vs `{[1]: 'a'}`) because `_compareCollections` used
shallow `containsKey` (Dart `List`/`Map`/`Set` `==` is identity) while
`_deepHashValue` hashed those keys deeply — an equals/hashCode contract violation
(#1551). Fix: keep the O(1) `containsKey` fast path for scalar keys and fall
back to symmetric consumed-index deep key matching (mirroring `_setEqualsIn`).

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Maps with collection keys compare equal by deep key matching (scalar keys keep the O(1) fast path) | `zorphy/test/runtime/equality_evaluated_test.dart`, `zorphy_annotation/test/equality_test.dart` | DONE |
| 2 | equals/hashCode stay consistent for collection-keyed maps | `zorphy_annotation/test/equality_test.dart` | DONE |

## Not covered by a test, and why

- None — the deep-map-key equality contract is asserted by the paired equality suites.