# TDD Cycle Log — 1392: composite `principalKey` getter must be the store's component Map

Scope: `zorphy/lib/src/emission/polymorphic_class_emitter/class_spec_keys.dart`
(`_principalKeyBody`) and `class_spec_stage.dart` (the getter's return type),
plus the paired tests and the #1392 store round-trip E2E.

A composite identity's generated `principalKey` getter returned a Dart RECORD
(`(sellerId: sellerId, sku: sku)`) since #997. `ZfaStore` keys composites by
the components `Map<String, Object?>` (`encodeKey`/`zfaPrincipalKeyOf`), and a
record has no canonical wire form — the store rejects it with `key.unsupported`
(a Dart record's fields cannot be enumerated without `dart:mirrors`). The fix
emits the getter as the ordered component `Map<String, Object?>` (matching
`encodeKey` byte for byte) while keeping the `<Root>Key` record typedef and the
`<Root>KeyField` predicates for the typed-predicate path. The entity base stays
parameterized with the record typedef (`ZorphyEntityBase<Id>` is a pure marker;
the validator ZORPHY_E007 and the #843 base assertion both expect the record
base, only the GETTER changes).

## Cycle 1 — RED: the record principalKey is rejected by the store (key.unsupported)

`test/emission/composite_principal_key_store_roundtrip_test.dart` generates a
composite-key entity with the local emitter and drives the real `zuraffa_core`
store through `entity.principalKey` (read/delete/compareAndSet/patch). With the
emitter unfixed (record getter), the probe fails at the first read:

**RED evidence (commands run, output excerpted):**

- Revert the fix (`git stash push -- lib/.../class_spec_keys.dart lib/.../class_spec_stage.dart`), then
  `dart test test/emission/composite_principal_key_store_roundtrip_test.dart`
  → `01:28 +0 -1: Some tests failed.` (exit 1 — the probe aborts on the record key):

```
the round-trip probe failed on the unfixed emitter — the composite principalKey
is still a record and the store rejects it with key.unsupported.
stderr:
Unhandled exception:
BoundaryViolationFailure(message: A principal key of runtime type
({String sellerId, String sku}) has no canonical form; a key must be null, a
String, num, bool, DateTime, enum, List or Map<String, Object?>, ... code:
key.unsupported, ...)
#0      zfaEncodePrincipalKey (package:zuraffa_core/.../zfa_principal_key.dart:195)
#1      zfaPrincipalKeyDigest
#2      _storedKeyFor (package:zuraffa_core/.../zfa_store_indexes.dart:16)
#3      _StoreIndexes.rawRead
#4      ZfaStore.read (package:zuraffa_core/.../zfa_store.dart:252)
#5      main (.../probe/bin/main.dart:23)
01:28 +0 -1: Some tests failed.
```

(The identical reproduction with the real `zuraffa_agent` `AgentTurnRecord` under
`zuraffa_core 8.0.0-dev.68`: upsert OK, `read(desc, turn.principalKey)` throws
the same `key.unsupported` — the issue's exact stack.)

## Cycle 2 — GREEN: the getter emits the component Map and every store op round-trips

With the fix applied, the same test passes, and the regenerated example fixture
shows the Map getter with the record base intact:

- `dart test test/emission/composite_principal_key_store_roundtrip_test.dart`
  → `01:24 +1: All tests passed!` (upsert → read via `entity.principalKey`
  returns the row; literal-map control; delete; compareAndSet; patch; the
  `KeyField.equals`/`isIn` predicate path still matches with required named
  params).
- Regenerated `example/lib/v3_archetypes/v3_archetypes.zorphy.dart`:
  `Map<String, Object?> get principalKey => <String, Object?>{'sellerId':
  sellerId, ...}` and `implements ZorphyEntityBase<CatalogItemKey>` (record
  base unchanged).

The full emission slice (round-trip + #843 E2E + both emitter unit tests) is
green; `dart analyze`/format clean on the touched paths.