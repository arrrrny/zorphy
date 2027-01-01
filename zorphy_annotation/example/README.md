# zorphy_annotation Example

Self-verifying runnable example covering `REQ-01` through `REQ-07` from
[`EXAMPLE_PLAN.md`](../../EXAMPLE_PLAN.md) using a local `path: ../` dependency.

## Setup & Run

```bash
cd zorphy_annotation/example
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart run
```

The runner executes offline with zero network calls, prints `[PASS] REQ-XX: ...`
for every requirement, and ends with `ALL CHECKS PASSED`.

## Feature × Public Surface × Assertion Matrix

| ID | Feature Area | Public Surface Covered | Core Assertions | Status |
| -- | ------------ | ---------------------- | --------------- | ------ |
| REQ-01 | Archetypes, Annotations & Bases | `ZorphyEntity`, `ZorphyState`, `ZorphyUnion`, `ZorphyIntent`, `ZorphyValue`, `ZorphyDomainBool`, `ZorphyRedacted`, `ZorphyMock`, `ZorphyMockPresets`, `ZorphyField`, `ZorphyIndex`, `*Base`, `ZorphyIntentDigestible`, `ZorphyIntentDigestCall`, `ZorphyIntentDigest` | Const construction for all annotations (single & composite `principalKey`, `replaySafe`); canonical SHA-256 intent digest invariant across nested map key ordering | PASS |
| REQ-02 | Wire Contracts & Boundary Results | `ZorphyWireEncodable`, `ZorphyBoundedWireEncodable`, `ZorphyPolymorphicWire`, `zorphyWireMaxDepth`, `ZorphyWireCodecEntry`, `ZorphyWireCodecTable`, `ZorphyWireMode`, `ZorphyBoundaryResult`, `BoundaryOk`, `BoundaryErr`, `FieldViolation` | Max-depth guard yields `BoundaryErr` with violation path & code; `strict` vs `tolerant` modes; codec table lookup & unknown-tag rejection | PASS |
| REQ-03 | Patch Algebra, List/Map Ops & Lenses | `ZorphyPatch`, `PatchValue`, `PatchUnchanged`, `PatchSet`, `PatchDelta`, `PatchNested`, `ListPatchOp` (all 6 variants), `MapPatchOp` (all 3 variants), `ListPatchDelta`, `MapPatchDelta`, `ZorphyPatchAlgebra`, `zorphyConflictPath`, `ZorphyPatchWire`, `PatchWireSet`, `PatchWireReplacement`, `ZorphyPatchWireDecodable`, `ZorphyDescriptorPatchWire`, `ZorphyLens`, `PatchBase` | Patch composition, conflict detection at JSON-pointer boundaries, `ListRemoveAt` documented `RangeError`, explicit `null` clear wire marker, `ZorphyLens` get-set/set-get/set-set laws | PASS |
| REQ-04 | Reflection-Free Descriptors & Key Digests | `ZorphyTypeDescriptor`, `ZorphyEntityDescriptor`, `ZorphySingleKeyDescriptor`, `ZorphyCompositeKeyDescriptor`, `ZorphyValueDescriptor`, `ZorphyIntentDescriptor`, `*Key*Digestible`, `*KeyDescriptorDigest` | Single & composite key digests, `keyDigestFromMap` round-trip, order sensitivity, delimiter collision freedom, null vs `'~null'` distinction | PASS |
| REQ-05 | Deep Collection Equality & Hashing | `ListEquality`, `MapEquality`, `ZorphyCollections`, `zorphyCollectionEquals`, `zorphyCollectionHash` | Order-insensitive nested map equality & matching hashes; order-sensitive list equality; shallow collection helper checks | PASS |
| REQ-06 | Query Filters, Sorts & Iterable Ops | `ZorphyDescriptorField`, `Filter` (all 14 variants), `FieldOps`, `CollectionFieldOps`, `StringFieldOps`, `NullableStringFieldOps`, `FilterOps`, `Sort`, `FieldSortOps`, `ZorphyQueryIterableExt` | Exact match subsets for all filter variants, safe `null` skipping in `NullableStringFieldOps`, asc/desc sorting | PASS |
| REQ-07 | Extended Filter/Sort Descriptors & `meta` | `ZorphyComparableFieldX`, `ZorphyNullableComparableFieldX`, `ZorphyBoolFieldX`, `ZorphyStringFieldX`, `ZorphyFieldListX`, `ZorphyFilter` (all 15 subtypes), `ZorphySort`, `ZorphyKeySort`, re-exported `meta` (`immutable`) | Exhaustive switch over all 15 `ZorphyFilter` subtypes; `byPointer` lookup; `ZorphySort` and tie-breaking `ZorphyKeySort` | PASS |

## Known Gaps & Workarounds

None for `zorphy_annotation`.
