# TDD Cycle Log — 892: descriptor `fromWire` forwards the wire mode

Scope: `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` (the
`ZorphyEntityDescriptor` seam) and
`zorphy/lib/src/emission/entity_descriptor_generator.dart` (the emitter).

## Cycle 1 — RED

Tests written first:

- `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` calls
  `descriptor.fromWire(raw, mode: ZorphyWireMode.strict)` on an
  interface-typed `ZorphyEntityDescriptor<_Entity>` and pins the contract:
  tolerant is the default, strict rejects an unknown key, and `migrateWire`
  runs before the strict key check.
- `zorphy/test/runtime/entity_descriptor_generator_test.dart` asserts the
  emitted descriptor declares
  `ZorphyWireMode mode = ZorphyWireMode.tolerant` and forwards it to the
  generated static decoder.
- `zorphy/test/emission/entity_descriptor_test.dart` adds the same
  tolerant/strict pair to the AOT probe over the real generated descriptor.

**RED evidence (commands run, outputs excerpted):**

- `dart test -j 2 test/runtime/entity_descriptor_evaluated_test.dart` →
  `00:00 +0 -1: Some tests failed.` (the seam declares no mode):

```text
00:00 +0 -1: loading test/runtime/entity_descriptor_evaluated_test.dart [E]
  Failed to load "test/runtime/entity_descriptor_evaluated_test.dart":
  test/runtime/entity_descriptor_evaluated_test.dart:47:40: Error: No named parameter with the name 'mode'.
        descriptor.fromWire(withUnknown, mode: ZorphyWireMode.strict).isOk,
                                         ^^^^
  test/runtime/entity_descriptor_evaluated_test.dart:54:38: Error: No named parameter with the name 'mode'.
        descriptor.fromWire(v1Payload, mode: ZorphyWireMode.strict).getOrThrow(),
                                       ^^^^
00:00 +0 -1: Some tests failed.
```

- `dart test -j 2 test/runtime/entity_descriptor_generator_test.dart test/runtime/entity_descriptor_evaluated_test.dart`
  → `00:00 +17 -2: Some tests failed.` (the emitter forwards nothing yet):

```text
Failing tests:
  test/runtime/entity_descriptor_generator_test.dart: EntityDescriptorGenerator fromWire forwards the wire mode to the static decoder
  test/runtime/entity_descriptor_generator_test.dart: EntityDescriptorGenerator the wire seams delegate to the generated static surface
```

The emitted-code assertion failed with:

```text
     Which: does not contain 'ZorphyWireMode mode = ZorphyWireMode.tolerant'
```

## Cycle 2 — GREEN

The seam grows `{ZorphyWireMode mode = ZorphyWireMode.tolerant}` and the
emitter forwards it as `return $name.fromWire(raw, mode: mode);` — the entity's
static decoder keeps owning the `migrateWire`-then-decode ordering.

- `dart test -j 2 test/runtime/entity_descriptor_generator_test.dart test/runtime/entity_descriptor_evaluated_test.dart`
  → `00:00 +19: All tests passed!`
- `dart test -j 2 test/emission/entity_descriptor_test.dart` (real
  build_runner fixture, AOT `dart compile exe`) →
  `01:35 +2: All tests passed!`
- `dart format` on the touched paths → 1 file reformatted (a test).
- `dart analyze` on the touched paths → `No issues found!`
- `zorphy_annotation`: `dart analyze` → `No issues found!`
- `zorphy_annotation`: `dart test -j 2` → `00:01 +163 -1: Some tests failed.`

The single annotation failure is pre-existing and unrelated:
`test/annotations_test.dart: v3 archetype annotations (issue #176) no
archetype declares a codegen toggle parameter` fails the same way on the
unmodified base tree (verified by stashing this change and re-running it).

## Golden

`zorphy/tool/api_summary_regenerate.sh` regenerated the committed public-API
golden; the only change is the seam row:

```text
-    fromWire (method: ZorphyBoundaryResult<T> Function(Map<String, Object?>))
+    fromWire (method: ZorphyBoundaryResult<T> Function(Map<String, Object?>, {ZorphyWireMode mode = ZorphyWireMode.tolerant}))
```

## Sliced verification

Ran the descriptor slice (`test/runtime/entity_descriptor_*`), the AOT
descriptor E2E (`test/emission/entity_descriptor_test.dart`) and the
`zorphy_annotation` suite. The full `zorphy` suite and the mutation gate are
deferred to the merge gate.
