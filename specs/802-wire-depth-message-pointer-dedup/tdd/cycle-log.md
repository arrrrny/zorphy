# TDD Cycle Log — 802: runtime maxDepth in the toWire guard; pointer literals once

Scope: `zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/lib/src/emission/json_pointer_emitter.dart`,
`zorphy/lib/src/emission/lens_emitter.dart`,
`zorphy/lib/src/emission/entity_fields_generator.dart`,
`zorphy/lib/src/emission/archetype_composer.dart`.

Two same-family changes from #802:

1. **Bug — the encode-side depth guard baked the generation-time `maxDepth` into
   the message.** `_leafToWireBody` built the recursion guard (issue #384) as
   `'… maxDepth $maxDepth …'` — Dart interpolation in the emitter, so the
   emitter's constructor value (default `64`) was written into the generated
   source as a literal. The guard itself (`if (depth > maxDepth)`) honored the
   **runtime** parameter, so a `maxDepth: 2` call tripped at depth 3 while the
   message claimed `maxDepth 64`, and the same call's `fromWire` violation was
   truthful (`depth <= $maxDepth`). The fix escapes the interpolation to
   `\$maxDepth` (runtime), matching `intent_emitter`'s `_depthGuard`.
2. **Enhancement — emit each field's JSON pointer literal once.** The
   `'/field'` literal was emitted independently in the `resolvePath` switch arm,
   the lens, and the `*Fields` descriptor (three-to-four independent mutants per
   field). Now one `static const String <field>Pointer = '/<field>';` per field
   is emitted once on the owning class and referenced from all three sites.

## Cycle 1 — RED: the encode guard message names the RUNTIME maxDepth

The behavioral test
`test/enterprise/wire_mode_and_max_depth_test.dart` encodes the contract: a
`toWire` call made with `maxDepth: 2` that trips the recursion guard must name
the runtime limit (`2`) in the violation message, not the generation-time
default (`64`). Run against the base (unfixed) `boundary_codec_emitter.dart`, the
emitter still interpolates the constructor value and the assertion fails.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/enterprise/wire_mode_and_max_depth_test.dart
```

  → `Bad state: FAILED: the encode guard message names the RUNTIME maxDepth (2), not 64`

## GREEN: the guard message names the runtime maxDepth

After escaping the interpolation to `\$maxDepth` in `_leafToWireBody`, the same
test passes:

```bash
dart test -j 2 test/enterprise/wire_mode_and_max_depth_test.dart
```

```text
00:00 +1: All tests passed!
```

## Pointer dedup — GREEN (behaviour-preserving mutant reduction)

The pointer-dedup change is verified by the touched emitter/golden suites, which
compile and execute the generated surface (pointer consts referenced from the
`resolvePath` arm, the lens, and the `*Fields` descriptor):

```bash
dart test -j 2 test/runtime/json_pointer_emitter_test.dart test/emission/entity_fields_generator_test.dart test/generation/issue_230_v3_lenses_e2e_test.dart
```

```text
All tests passed!
```

## No-regression checks

```bash
dart test -j 2 test/golden/entity_and_value_golden_test.dart test/golden/boundary_codec_golden_test.dart test/golden/archetype_composer_golden_test.dart test/golden/mock_data_compile_test.dart test/golden/polymorphic_patch_golden_test.dart test/golden/patch_golden_test.dart
dart test -j 2 test/release/wire_capability_matrix_test.dart test/audit/deterministic_structural_guards_test.dart
dart analyze lib/src/emission/
```

- golden/compile slice: **All tests passed!**;
- release matrix + structural guards: **All tests passed!**;
- `dart analyze lib/src/emission/`: **No issues found!**;
- full suite deferred to the merge gate.