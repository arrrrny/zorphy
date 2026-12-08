# TDD Cycle Log — 802: runtime maxDepth in the toWire guard; pointer literals once

Scope: `zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/lib/src/emission/json_pointer_emitter.dart`,
`zorphy/lib/src/emission/lens_emitter.dart`,
`zorphy/lib/src/emission/entity_fields_generator.dart`,
`zorphy/lib/src/emission/archetype_composer.dart`.

**Every command in this log runs from the `zorphy/` package directory** — the
test paths below are relative to it, and `dart test` from the repository root
finds no such file.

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

## Pointer dedup — RED then GREEN (behaviour-preserving mutant reduction)

The dedup has no behaviour of its own to assert (the const holds the same
string), so the falsifiable behaviour is the COUNT: a field's `'/field'` literal
must exist once in the composed library, not once per site. `json_pointer_emitter_test.dart`
asserts that count on the composed source (`ArchetypeComposer().compose(ir)`),
which is the whole generated library — const declaration, `resolvePath` arms,
`<Name>Lenses.path`, `<Name>Fields.pointer` and the boundary codec's decode path
together.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 1 test/runtime/json_pointer_emitter_test.dart
```

  → `00:01 +3 -1: JsonPointerEmitter pointer constants (arrrrny/zorphy#802) a composed field owns exactly ONE pointer literal (#802, #803) [E]`
  → `Expected: <1>` / `Actual: <2>`

Two literals is the base behaviour: `_readField` re-emitted `'/id'` on the decode
side while the const declared the same segment. With the decode path referencing
the declared constant, the same suite is GREEN:

```bash
dart test -j 2 test/runtime/json_pointer_emitter_test.dart test/emission/entity_fields_generator_test.dart test/generation/issue_230_v3_lenses_e2e_test.dart
```

```text
All tests passed!
```

A node that declares its own `resolvePath` **field** keeps its pointer constants
but gets no static `resolvePath` **method** (it would clash with the instance
field), so it has no resolver arm to reference them — the lens, the descriptor
and the codec still do, which is why the constants stay.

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

## Cycle 3 — review round: the decode side, the cross-class references, the guard

Three review findings on #803, each with its own falsification:

1. **The dedup stopped one surface short (🟡).** `BoundaryCodecEmitter._readField`
   re-emitted `'/field'`, so a field owned two independent literals — the exact
   survivor class #802 set out to remove. The codec now takes
   `JsonPointerEmitter.pointerConstNames()` (the allocation the class DECLARES)
   and references it, unqualified, because the codec members live on the same
   class as the const. Nodes that receive no constants (generic, intent) keep the
   literal.
2. **The cross-class references were untested (🔵).** `<Name>Lenses.path` and
   `<Name>Fields.pointer` read the const from a SIBLING class, so a `_`-prefixed
   spelling is read across a class boundary. The `$Collide` test now composes the
   entity and asserts `path: Collide._idPointer,` and
   `pointer: Collide._idPointer,` against the `static const String _idPointer`
   the entity declares.
3. **A constant named like its own class (Major).** A class `FooPointer` with a
   field `Foo` allocated `FooPointer` — the enclosing class's name, which Dart
   rejects as a member, so the library did not compile. The allocation now
   reserves `className` as well (`allocatePointerConstNames(memberNames,
   fieldNames, className)`), and every one of the four call sites passes the
   entity's clean name, so the declaration and its references move together.
4. **The scanner's forward-progress guard carried unkillable mutants (Major).**
   `i = endLine > i ? endLine : i + 1` is unreachable in both arms — the real
   `_findDeclarationEnd` always advances — so the sweep's `i + 1` -> `i - 1` and
   `>` -> `>=` mutants survived, and survivors are failures. The guard is now the
   exported, `@visibleForTesting` `nextScanLine(endLine, startLine)`, driven
   directly by the kill-set so the non-advancing arm is reached and `>` is
   distinguished from `>=`.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 1 test/runtime/json_pointer_emitter_test.dart
```

  → `00:01 +3 -1: JsonPointerEmitter pointer constants (arrrrny/zorphy#802) a composed field owns exactly ONE pointer literal (#802, #803) [E]`
  → `Expected: <1>` / `Actual: <2>`

```bash
dart test -j 1 test/runtime/json_pointer_emitter_test.dart -n "named like the class"
```

  → `Expected: contains 'static const String _FooPointer = \'/Foo\';'` /
    `Actual: 'final class FooPointer implements ZorphyEntityBase<String> { const
    FooPointer.fromTrusted({required this.id, required this.Foo, });\n'` — the
    composed library declares no `_FooPointer` at all without the reservation.

```bash
dart test -j 1 test/runtime/declaration_scanner_survivors_test.dart
```

  → with the fallback mutated `startLine + 1` -> `startLine - 1`:
    `00:00 +39 -2: forward progress past a declaration (L136, L174) an end equal
    to the start still advances one line [E]` / `Expected: <6>` / `Actual: <4>`
  → with `endLine > startLine` mutated to `>=`:
    `00:00 +39 -1: … an end equal to the start still advances one line [E]` /
    `Expected: <6>` / `Actual: <5>`

Both mutants die on the unmutated suite, which is the difference from the
inlined guard: there the same tests PASSED against both mutants (they were
survivors).

The GREEN run for the round (sliced; the full suite is the merge gate's):

```bash
dart test -j 2 test/runtime/json_pointer_emitter_test.dart test/runtime/declaration_scanner_survivors_test.dart test/emission/entity_fields_generator_test.dart test/emission/dollar_field_name_escape_test.dart test/emission/generic_boundary_codec_test.dart test/enterprise/wire_mode_and_max_depth_test.dart test/enterprise/schema_version_field_collision_test.dart
```

```text
All tests passed!
```
