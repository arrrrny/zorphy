# TDD Test List — 1595: eliminate double re-parse in `removeField` + memoize `_visibleFields`

Feature: `EntityCreator.removeField` re-parsed the target entity file a second
time to recompute the remaining getters (that second list is exactly the first
class's getters minus the removed member), and `JsonPointerEmitter`'s
`_JsonPointerFields._visibleFields` recomputed the visible-field map at every
call site. Both are pure performance defects — output-identical by
construction — invisible to behavioral tests and only visible as wasted
parses/recomputations (#1595).

The RED evidence for every row below lives in `tdd/cycle-log.md` (RED shape 2:
behaviour-preserving mutation sweep).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `removeField` computes the remaining getters from the single parse (no re-parse) and emits the exact remaining getters, in order | `zorphy/test/cli/entity_creator_remove_field_reuse_test.dart` | DONE |
| 2 | Removing a middle/last field leaves the earlier getters intact; a multi-variable field declaration is not a getter and survives a getter removal; only-getter → empty; post-removal output parses clean | `zorphy/test/cli/entity_creator_remove_field_reuse_test.dart` | DONE |
| 3 | The memo returns exactly the pure function's result: inherited-via-`superTypes` visibility, inherited pointer consts, subtype-only dispatch — the anti-mask for a mis-keyed/stale cache | `zorphy/test/emission/json_pointer_emitter_internal_test.dart` | DONE |
| 4 | The changed operator is asserted: flipping the removed re-parse's filter (`!=` → `==`) fails the regression (cycle-log Cycle 1) | `zorphy/test/cli/entity_creator_remove_field_reuse_test.dart` | DONE |

## Not covered by a test, and why

- The memo itself is a pure optimization with no output-affecting branch —
  "always recompute" is an equivalent mutant by construction, so no RED row
  exists for the cache keying; the paired suite in row 3 is the anti-mask
  (a mis-keyed/stale cache would fail it).
- The redundant re-parse it removes had no undetected mutants on base (the
  existing removeField tests fully covered it) — cycle-log Cycle 2 records the
  base/head mutation comparison (same 7 pre-existing survivors, all in methods
  this PR does not touch; coverage-neutral).