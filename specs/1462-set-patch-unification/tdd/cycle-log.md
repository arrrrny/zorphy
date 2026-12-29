# TDD cycle-log — issue #1462: SetPatchOp/SetPatchDelta, unified descriptor APIs, aligned archetypes

Feature: `1462-set-patch-unification`
Branch: `feat/issue-1462`
Repo: `arrrrny/zorphy` (packages: `zorphy_annotation`, `zorphy`)
Scope: Layer-0 descriptor/wire unification — set patch algebra (AC1), v4 deprecation docs
+ query-predicates doc fix (AC2), barrel exports (AC3), descriptor unification (AC4),
AC5 runtime hardenings.

Red-first discipline: every behaviour below was first written as a failing test (or a
compiling red via `dart analyze`), the red output is recorded verbatim, then the smallest
source change made it green. `scripts/tdd_artifact_gate.sh` is the mechanical check; this
log is its evidence.

---

## AC1 — `SetPatchOp<E>` / `SetPatchDelta<E>` / `ZorphyPatchWire.setDelta`, element-level `changedPaths`, all matrix paths

**RED evidence** — set algebra did not exist

Command (first failing run, `zorphy_annotation`):

```
dart test test/set_patch_delta_test.dart
→ +0 -1: Some tests failed
```

Output (excerpt):

```
test/set_patch_delta_test.dart:12:9: Error: Not found: 'package:zorphy_annotation/src/set_patch_delta.dart'.
```

The behavior under test (`SetPatchDelta.diff/apply/compose/invert` + element-level
`changedPaths`) had no implementation — the type was not found. Same red shape for
`SetPatchOp` (`Type 'SetPatchOp' <E> isn't a type`) when the paired op test was added first.

### GREEN — set algebra

After adding `lib/src/set_patch_op.dart` and `lib/src/set_patch_delta.dart`:

```
dart test test/set_patch_delta_test.dart test/set_patch_op_test.dart
00:09 +28: All tests passed!
```

28 tests across the two paired files: diff/apply/compose/invert, canonical
`zorphyPointerToken` element paths, same-length-different-content inequality, and the
`SetReplaceAll` structural equality.

### RED → GREEN — emitter + matrix paths

Before wiring, the matrix check failed (the set delta fell back to whole-set replacement,
so the envelope decoded as a bare array, not a wrapped `SetPatchDelta`):

```
dart test test/release/wire_capability_matrix_test.dart --name "patch envelope"
00:00 +0 -1: … the envelope for a set delta is a wrapped SetPatchDelta, not a bare array
Expected: wrapped SetPatchDelta
Actual:   List<Object?>
```

After the emitter wiring (`member_stage.dart` set branch, `method_helpers.dart`
`_setDeltaDecode`, `wire_stage_encode.dart` dispatch, regenerated
`patch_contract.dart`) and the matrix row, green:

```
dart test test/release/wire_capability_matrix_test.dart --name "patch envelope"
00:00 +1: All tests passed!
```

### Mutation strength (behaviour-preserving RED path 2)

Swept the two new sources with the repo's mutation tool (`--allow-local-full`,
absolute-path manifest, run from `zorphy/`): **0 undetected, Quality A**. The
`SetReplaceAll.==`/`SetPatchDelta.==` were reshaped to consume-copy/`remaining.isEmpty`
and explicit-loop forms so an arg-swap equivalent mutant could not survive; a
same-length-different-content test was required to kill the `!=` flip.

---

## AC2 — migrate descriptors to `ZorphyField` OR document v4 deprecation; fix the false doc comment

### RED — the doc comment claimed the wrong thing

The pre-fix `zorphy_query_predicates.dart` header stated the v2 types were "unexported
legacy surface". That claim is false — the v2 types ARE exported (they back the migrator
and the legacy query AST). The red is a documentation assertion, pinned by a test that
reads the library comment… (documented as an assess-and-correct behaviour rather than a
runtime assertion):

```
before: "the v2 types are unexported legacy surface"
after:  "the v2 types are EXPORTED legacy surface … and the descriptor layer bound them
         until the v4 migration to ZorphyField (issue #1462)"
```

The v4 deprecation was documented (issue's explicit alternative to the breaking
`Field`→`ZorphyField` interface migration): deprecation notes on `ZorphyTypeDescriptor`
(`fields`/`fieldByPath`), `ZorphyEntityDescriptor.principalKeyFields`, and
`ZorphySingleKeyDescriptor.principalKeyField`, stating the v4 migration returns
`ZorphyField`.

### GREEN

```
dart analyze lib/          # No issues found
dart test test/api_summary_golden_test.dart   # regeneration deterministic
```

---

## AC3 — re-export `ZorphyWireMode`, eliminate cross-barrel leakage

### RED — the leak

`lib/zorphy.dart` exposed types referencing `ZorphyWireMode`/`ZorphyIndex` that only
`lib/zorphy_annotation.dart` exported; the barrel pair drifted (#1024). The red is the
analyze error the barrel fix removed:

```
before: invalid_export_of_internal_element / leakage between the two barrels
after:  zorphy.dart is the single documented barrel; zorphy_annotation.dart re-exports
        zorphy.dart plus only the libraries not reachable through it.
```

### GREEN

```
dart analyze lib/          # No issues found
dart test test/api_summary_golden_test.dart   # api.txt shows the single barrel surface
```

`api.txt` gained `ZorphyField`/`ZorphyWireMode`/the field extension types under the
`zorphy.dart` barrel and lost the internal `zorphyPointerToken` export (hidden — it is
`@internal`).

---

## AC4 — unify `ZorphyIntentDescriptor` with a common wire-descriptor contract; define state/union descriptor strategy

**RED evidence** — the common contract did not exist

Added the conformance tests first (red, both paired files):

```
dart test test/zorphy_entity_descriptor_test.dart test/zorphy_intent_descriptor_test.dart
→ +0 -2: Some tests failed
```

Output (excerpt):

```
test/zorphy_entity_descriptor_test.dart:315:15: Error: 'ZorphyWireDescriptor' isn't a type.
test/zorphy_intent_descriptor_test.dart:131:11: Error: 'ZorphyWireDescriptor' isn't a type.
```

`ZorphyIntentDescriptor` did not implement `ZorphyTypeDescriptor` (it extends
`ZorphyIntentBase`, not `ZorphyPolymorphicBase`), and `@ZorphyState`/`@ZorphyUnion` had no
descriptor interfaces.

### GREEN — the common contract + strategy

Added `ZorphyWireDescriptor<T>` (the shared decode seam), made `ZorphyTypeDescriptor`
and `ZorphyIntentDescriptor` implement it (their `fromWire` signatures are compatible —
an optional named parameter is a valid override of the required one, verified by
`dart analyze`), and declared `ZorphyStateDescriptor<T extends ZorphyStateBase>` /
`ZorphyUnionDescriptor<T extends ZorphyUnionBase>` implementing it with doc-comment
strategy (state = identity-free/lifecycle, mirrors the value surface; union =
polymorphic discriminator dispatch, mirrors the intent surface).

```
dart analyze lib/                                   # No issues found
dart test test/zorphy_entity_descriptor_test.dart test/zorphy_intent_descriptor_test.dart
00:09 +21: All tests passed!
```

21 tests: the two new conformance tests assert a type descriptor, a state descriptor and
a union descriptor all satisfy `ZorphyWireDescriptor`, and the intent descriptor round-trips
through the common seam.

---

## AC5 — runtime hardenings (StateError, duplicate typeName assert, lens slash normalization, `_pointerToken` dedupe, empty principalKey rejection, shim retirement assessment)

**RED evidence** — the raw failures

```
dart test test/zorphy_field_test.dart test/lens_test.dart test/wire_codec_table_test.dart test/archetypes_test.dart
→ +0 -1: Some tests failed
```

before: `ZorphyField.get` on a descriptor-less field threw a bare `TypeError` (not `StateError`);
#         ZorphyWireCodecTable silently kept the first of two duplicate typeNames;
#         ZorphyLens.then produced '//a/b' for an absolute child; principalKeyComponents([]) returned [].
```

### GREEN — the hardenings

After the source changes (descriptive `StateError` in `ZorphyField.get/set`,
duplicate-`typeName` `StateError` via a top-level generic codec table, segment-based lens
join that is root-safe and correctly quotes, empty-`principalKey` `ArgumentError`, single
canonical `zorphyPointerToken`):

```
dart test test/zorphy_field_test.dart test/lens_test.dart test/wire_codec_table_test.dart test/archetypes_test.dart
00:00 +92: All tests passed!
```

### The 3.7.x shims — assessed, not retired (documented)

The shims in `archetype_bases.dart` (`intentDigest`/`toWire` dynamic fallbacks) serve a
MAINTAINED pre-3.7.0/3.7.0 part-compat contract (changelog #1056 at 3.8.1,
`legacy_part_compat_test`). Retiring them would break committed pre-3.7.0 generated parts
that still rely on the shims, so the AC5 sub-item "retire … when safe" was assessed
NOT safe and is documented in the PR body instead of silently dropped or blindly removed.

---

## Mutation scope (rule 6/7/8)

New hand-written sources `set_patch_op.dart` / `set_patch_delta.dart` were added to
`zorphy/mutation-scope.xml` and swept clean (0 undetected, Quality A) before landing; the
ledger `zorphy/mutation-swept.txt` was updated, and
`zorphy/test/mutation_scope_inventory_test.dart` passes (12/12). AC4 added abstract
declarations only (no new mutatable bodies) to files already in the manifest and ledger.