# TDD Cycle Log — 1274: reflection-free patchFromWire and keyDigestFromKey on the descriptor

Issue: arrrrny/zorphy#1274.

The capability members are opt-in interfaces (the `ZorphyBoundedWireEncodable`
shape, issue #1041) + base-typed extension dispatch, emitted by
`EntityDescriptorGenerator`. Three cycles: the runtime seam, the emitter, and
the real build_runner output under AOT.

---

## Cycle 1 — the runtime seam: capability interfaces + extension dispatch

`zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` declares
`ZorphyPatchWireDecodable` (`patchFromWire`), `ZorphyKeyMapDigestible`
(`keyDigestFromMap`), `ZorphySingleKeyDigestible` /
`ZorphyCompositeKeyDigestible` (`keyDigestOf`), each with a base-typed
extension that dispatches on the capability and throws a named
`UnsupportedError` for a descriptor generated before them.

**RED evidence.** Against the unfixed tree, the capability names and the
extension members did not exist:

- `cd zorphy_annotation && dart test -j 2 test/zorphy_entity_descriptor_test.dart test/legacy_part_compat_test.dart`
  → `00:00 +0 -2: Some tests failed.`

```
test/legacy_part_compat_test.dart:65:23: Error: The method 'patchFromWire' isn't defined for the type 'ZorphyEntityDescriptor<LegacyEntity>'.
test/legacy_part_compat_test.dart:66:23: Error: The method 'keyDigestFromMap' isn't defined for the type 'ZorphyEntityDescriptor<LegacyEntity>'.
00:00 +0 -2: Some tests failed.
```

**GREEN step.** The same command after the runtime landed:

- `cd zorphy_annotation && dart test -j 2 test/zorphy_entity_descriptor_test.dart test/legacy_part_compat_test.dart`
  → `00:00 +12: All tests passed!`

---

## Cycle 2 — the emitter: `EntityDescriptorGenerator` emits the capability surface

`zorphy/lib/src/emission/entity_descriptor_generator.dart` (+ `sections_a`,
`sections_b`) emits the `implements` capability clauses, `patchFromWire`
(delegates to `<Name>Patch.fromWire` and folds into
`ZorphyBoundaryResult<ZorphyPatch<T>>`), `keyDigestFromMap` (validates through
`decodeKey`, formats through the `_keySegment` chain) and `keyDigestOf` (one
`_keySegment` per component, in declaration order) — identity-bearing
descriptors only; a `@ZorphyValue` descriptor carries none.

**RED evidence.** Against the unfixed emitter, the new assertions found no
emitted members:

- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart test/emission/entity_descriptor_generator/sections_b_test.dart`
  → `00:02 +22 -6: Some tests failed.`

```
EntityDescriptorGenerator.keyDigestOf (issue #1274) a single-key descriptor digests the typed key through _keySegment: FAILED
EntityDescriptorGenerator.keyDigestOf (issue #1274) a composite-key descriptor walks its components in declaration order: FAILED
EntityDescriptorGenerator.patchFromWire + keyDigestFromMap (#1274) patchFromWire delegates to the entity patch static and folds to ZorphyPatch<T>: FAILED
EntityDescriptorGenerator.patchFromWire + keyDigestFromMap (#1274) keyDigestFromMap validates through decodeKey and formats through _keySegment: FAILED
+ 2 more (capability implements clauses)
00:02 +22 -6: Some tests failed.
```

**GREEN step.** The same command after the emitter landed:

- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart test/emission/entity_descriptor_generator/sections_b_test.dart`
  → `00:03 +28: All tests passed!`

---

## Cycle 3 — the real build output under AOT (acceptance criteria 1 and 2)

`zorphy/test/emission/entity_descriptor_test.dart` gains an AOT probe over the
REAL `build_runner` output (`example/`, provisioned on demand, `dart compile
exe`): a generic helper holding only the descriptor round-trips
`patch.toWire()` → `descriptor.patchFromWire(wire)` identically to
`ProductPatch.fromWire(wire)` (happy path, corrupt envelope, strict mode), and
`keyDigestFromMap(encodeKey(entity)) == keyDigest(entity)` byte-for-byte for
`Product` (single key) and `CatalogItem` (composite, nullable `sku`, null and
non-null), plus `keyDigestOf` parity on both key families.

**RED evidence.** Against the unfixed emitter the generated descriptor carried
none of the members, so the probe failed to compile:

- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_test.dart --plain-name "descriptor.patchFromWire and keyDigestFromMap match the concrete seams (issue #1274)"`
  → `01:05 +0 -1: Some tests failed.`

```
dart compile exe failed:
Error: AOT compilation failed
Bad state: Generating AOT kernel dill failed!
01:05 +0 -1: Some tests failed.
```

**GREEN step.** The same command after regenerating the fixture with the new
emitter (the stale provisioned part was deleted first —
`provisionExampleFixture` only builds when the file is missing):

- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_test.dart --plain-name "descriptor.patchFromWire and keyDigestFromMap match the concrete seams (issue #1274)"`
  → `00:04 +1: All tests passed!`
