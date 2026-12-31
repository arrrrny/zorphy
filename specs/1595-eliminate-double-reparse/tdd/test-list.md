---
feature: 1595-eliminate-double-reparse
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1595: Eliminate double re-parse in `EntityCreator.removeField` & memoize `_visibleFields`

Backfilled (issue #392, scope B). RED/GREEN evidence lives in `tdd/cycle-log.md` (behaviour-preserving refactor; the mutation evidence is the brief's line-scoped alternative).

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `removeField` parses the target file once — reuses the single parse and drops the redundant re-parse of `withoutMember` | #1595 | unit | DONE | `zorphy/test/cli/entity_creator_remove_field_reuse_test.dart` |
| A2 | `JsonPointerEmitter` computes `_visibleFields(node)` once per node per emission pass (per-instance memo in `_JsonPointerFields`) | #1595 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_internal_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | removing a middle/last getter leaves the exact remaining getters in order; a multi-variable field is not a getter and survives; only-getter removal yields empty; output parses clean | #1595 | unit | DONE | `zorphy/test/cli/entity_creator_remove_field_reuse_test.dart` |
| N2 | inherited-via-`superTypes` visibility and pointer consts resolve through the memoized `_visibleFields` | #1595 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_internal_test.dart` |
| N3 | subtype-only dispatch through the memoized map | #1595 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_internal_test.dart` |

## Out of scope

- Any behavior change, any other emitter/class, any public API change (output-identical refactor per the spec).

## Verification commands

- Paired suites: `cd zorphy && dart test -j 2 test/cli/entity_creator_remove_field_reuse_test.dart test/emission/json_pointer_emitter_internal_test.dart`
- Mutation evidence (line-scoped operator kill + base vs head full-file sweep): `tdd/cycle-log.md` per `scripts/tdd_artifact_gate.sh`