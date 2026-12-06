# TDD Test List — 802: runtime maxDepth in the toWire guard; pointer literals once

Feature: two same-family changes from #802. (1) Bug — the encode-side depth
guard baked the generation-time `maxDepth` into the violation message while the
guard itself honored the runtime parameter, so a `maxDepth: 2` call tripped at
depth 3 claiming `maxDepth 64`; the fix escapes the interpolation to
`\$maxDepth` (runtime). (2) Enhancement — each field's JSON pointer literal is
emitted once as `static const String <field>Pointer = '/<field>';` on the
owning class and referenced from the `resolvePath` arm, the lens, and the
`*Fields` descriptor. Companion to
`specs/802-wire-depth-message-pointer-dedup/tdd/cycle-log.md`; RED→GREEN
evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A `toWire` call with `maxDepth: 2` that trips the recursion guard names the RUNTIME limit (2) in the violation message, not the generation-time default (64) | `zorphy/test/enterprise/wire_mode_and_max_depth_test.dart` | DONE |
| 2 | Each field's JSON pointer literal is emitted once and referenced from the resolvePath arm, the lens, and the `*Fields` descriptor | `zorphy/test/runtime/json_pointer_emitter_test.dart` | DONE |
| 3 | The generated `*Fields` descriptor surface compiles and analyzes clean with the shared pointer consts | `zorphy/test/emission/entity_fields_generator_test.dart` | DONE |
| 4 | The generated lenses resolve paths through the shared pointer consts end to end | `zorphy/test/generation/issue_230_v3_lenses_e2e_test.dart` | DONE |
| 5 | Golden/compile suites stay green (entity/value, boundary codec, archetype composer, mock data, polymorphic patch, patch) | `zorphy/test/golden/` | DONE |
| 6 | Wire capability matrix and deterministic structural guards stay green | `zorphy/test/release/wire_capability_matrix_test.dart`, `zorphy/test/audit/deterministic_structural_guards_test.dart` | DONE |

## Notes

- Full-suite execution is deferred to the merge gate; `dart analyze lib/src/emission/` is clean.