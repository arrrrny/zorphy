# TDD Test List — 433: dynamic patch value decoder keeps a legal null

Feature: correct `zorphy/lib/src/emission/polymorphic_patch_emitter.dart` so a
`Map<String, dynamic>?` field's map **value** decoder is emitted with
`nullable: true` and a top-level `dynamic` field emits the explicit-null CLEAR
branch — a legal `null` (e.g. `{'const': null}`) is retained, not rejected at
the boundary. Companion to
`specs/433-dynamic-patch-null-decoder/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | The `Map<String, dynamic>` value decoder is emitted with `nullable: true` | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | DONE |
| 2 | A top-level `dynamic` field gets the explicit-null CLEAR branch | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | DONE |
| 3 | A null map value decodes cleanly and is retained at the wire boundary | `zorphy/test/runtime/polymorphic_patch_wire_test.dart` | DONE |
| 4 | Non-null `argSchema` maps still decode unchanged | `zorphy/test/runtime/polymorphic_patch_wire_test.dart` | DONE |

## Notes

- The evaluated suite pins the emitted fragment; the runtime wire suite proves
  the decoded behavior. Both are part of the fast `test/runtime/` scope.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.