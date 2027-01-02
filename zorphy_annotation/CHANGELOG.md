## [3.11.10] - 2027-01-02

### Changed

- Lockstep 3.11.10 backport release with `zorphy` and `zorphy_migrator`; no
  annotation API change (carries PR #1768 enum-barrel fix for #1769).

## [3.11.9] - 2026-12-31

### Change
- Publish zorphy 3.11.9 containing #1424 (#1396 dart-format fix) for the zuraffa_ui ^3.11.x fleet lockstep (#468/#496)

## [3.11.8] - 2026-12-29

### Change
- Lockstep release 3.11.8 with zorphy and zorphy_migrator; no annotation API change (`zorphy_query_predicates.dart` split into parts, #1371; internal constraint floor for dependents raised to ^3.11.8 per #1226)

## [3.11.7] - 2026-12-27

### Change
- Lockstep release 3.11.7 with zorphy and zorphy_migrator; no annotation API change (internal constraint floor for dependents raised to ^3.11.7 per #1226)

## [3.11.6] - 2026-12-27

### Change
- Release 3.11.6

## [3.11.5] - 2026-12-26

### Change
- fix(zorphy): format generated parts at >=3.13 so emitter output matches repo dart format canonical (#1363, closes #1358)
## [3.11.4] - 2026-12-25

### Change
- 3.11.4: mutation tooling refresh (zuraffa_mutation_test 2.0.7, zuraffa_mutation_gate 0.19.0), file decompositions and repair fixes, lock/scope refreshes.
## [3.11.3] - 2026-12-24

### Fixed

- **An archetype's bases are matched by declaring library**, and a refusing
  check is isolated (#1310, #1311, #1312, #1314, #1316, #1317).
- **Ladder-extension cheap rung** for fast fixed test files (#1303).
- Format the format-gate fixtures.

### Changed

- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.6.

## [3.11.2] - 2026-12-23

### Added

- **`@ZorphyIntent` digests are scoped by identity, with `includeInDigest`
  opting a field in (#1273).**
- **Nested index paths, field wire options and union generic lowering are
  implemented (#1275).**

### Fixed

- **The parser accepts imported `@ZorphyValue`/`@ZorphyUnion` intent fields**
  and aligns `dynamic` (#1272, #1277).
- **`@ZorphyIntent` collection fields are snapshotted (#1280).**
- The hierarchy resolver is split back under the 350-LOC ceiling.

### Changed

- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.5 and
  `zuraffa_mutation_gate` 0.18.7.

## [3.11.1] - 2026-12-23

### Added

- **`ZorphyEntityDescriptor` gains reflection-free `patchFromWire` and
  `keyDigestFromKey` (#1274).**

### Changed

- The test-coverage floor is ratcheted to 98.0 after a measured 98.45%.
- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.4 and
  `zuraffa_mutation_gate` 0.18.6.

### Fixed

- `zorphy/api.txt` is regenerated for the merged descriptor surface.

## [3.11.0] - 2026-12-22

### Added

- **An imported generated union root resolves through its spec (#1257).**
- **A foreign-package archetype field seeds through its MockData**, judged by
  assignability to the field type (#1262, #1263).

### Changed

- Three modules are decomposed under the 350-LOC ceiling (#1250), and the
  hierarchy resolver is split into parts (#1265).
- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.3,
  `zuraffa_mutation_gate` 0.18.5 and `benchmark_harness` 2.4.1.

### Fixed

- **The docs build reports INCONCLUSIVE-OFF-HOST on an older host Node (#1246).**
- **The tdd gate reads the unchanged-test lock without a SIGPIPE-prone
  pipeline (#1267).**
- **`print()` diagnostics are routed through logging and an injectable sink
  (#1269).**

## [3.10.2] - 2026-12-21

### Fixed

- **A union field keeps its sealed type and its GraphQL codec (#1238).**
- **A covariant-narrowed lens setter arm is cast to the leaf type (#1239).**
- **The patch copyWith carrier drops an unnecessary nullable cast (#1236).**
- **Builder output is a dart format fixed point for SDK 3.11 colocated parts (#1232).**
- **The internal annotation floor is raised to the release and gated (#1226).**

### Changed

- **ci: the local gate declares its 10800s budget (#1234).**

## [3.10.0] - 2026-12-20

### Added

- **Typed wire codec tables (#1188).** Added `ZorphyWireCodecEntry<T>` and `ZorphyWireCodecTable<Base>` with deterministic type-name lookup, encoding, and decoding. Unknown names, unregistered values, and rejected wire maps answer `null` rather than falling back to dynamic dispatch.

### Fixed

- **Patch deltas compare nested values structurally (#1206).** List and map deltas no longer emit spurious operations for rebuilt collections with identical contents. Intent digest canonicalization now rejects cycles and excessive depth and normalizes negative zero.
- **Filter wire decoding is bounded and type-safe (#1205).** `ZorphyFilter.fromWire` reports malformed input with `FormatException`, enforces `maxDepth` across nested filters, and rejects cyclic payloads instead of overflowing the stack.

### Changed

- **Public wire APIs use `Object?` instead of `dynamic` (#1205).** Filter and sort wire maps and nested filter references now use `Map<String, Object?>` and `ZorphyFilter<Object?>`.
- **Annotation generics declare their implicit bounds (#1211).** `ZorphyField<T extends Object?, V extends Object?>` and `ZorphyIndex<T extends Object?>` avoid `dynamic` inference at annotation sites under `strict-inference`.
- **The A+ analyzer baseline and API goldens are current (#1208, #1221).** This release commit introduces no additional runtime API change beyond the merged changes above; it is version-locked with `zorphy` and `zorphy_migrator` 3.10.0.

## [3.9.6] - 2026-12-17

### Change
- split the descriptor surface into `ZorphyTypeDescriptor` (shared wire half) and the identity-free `ZorphyValueDescriptor` family seam (#1167)

## [3.9.5] - 2026-12-16

### Change
- skip the no-op Object cast in a promoted field's copyWith carrier

## [3.9.4] - 2026-12-16

### Change
- skip the no-op Object? field cast so --fatal-infos stays clean

## [3.9.3] - 2026-12-16

### Change
- follow barrel exports in the same-package closure
## [3.9.2] - 2026-12-15

### Change
- emission fixes, a green sweep baseline and the release gate
## [3.9.1] - 2026-12-14

### Change
- emit the zorphy wire annotation and resolve a kept @JsonKey
## [3.9.0] - 2026-12-14

### Removed

- **The deprecated v2 surface (#1027).** `List_E` (replacement: a plain
  `List`), `Opt` / `OptExtension` (replacement: nullable values), the legacy
  `Patch<T>` entry point including `Patch.fromJson` (replacement:
  `ZorphyPatch<T>`), `MergeMode` (replacement: the v3 shared-part builder,
  `ZorphySharedPartBuilder`), and the `ZorphyScalarKeyAccess` extension
  (replacement: `principalKeyFields`, `encodeKey`, `keyDigest`).

### Changed

- **Layer 0 is `crypto` + `meta` only (#1027).** `json_annotation` is no
  longer a dependency and is no longer re-exported from the barrel. The
  generator still reads `@JsonKey(name: ...)` by analyzer URI, so declare
  `json_annotation` in your own dependencies and add
  `import 'package:json_annotation/json_annotation.dart';` yourself when you
  use it.

## [3.8.5] - 2026-12-14

### Change
- intent discriminator validation and the tag local
## [3.8.4] - 2026-12-13

### Changed

- Lockstep release with `zorphy` 3.8.4; no API change in this package.

## [3.8.3] - 2026-12-13

### Changed

- Lockstep release with `zorphy` 3.8.3; no API change in this package.

## [3.8.2] - 2026-12-13

### Added

- **Generic dispatch codecs and the entity-only descriptor** (#1072): the
  archetype surface can describe and decode a part without naming its concrete
  type.
- **`@ZorphyField` wire metadata** (#1061) for per-field wire names and defaults.

### Changed

- **`toWire` lives on the opt-in `ZorphyBoundedWireEncodable`.** A class that
  carries a wire codec declares it beside its family marker —
  `implements ZorphyEntityBase<Object>, ZorphyBoundedWireEncodable` — because the
  archetype bases are deliberately memberless (zorphy #1056), so a bare
  `@override toWire` no longer overrides anything and fails `--fatal-infos`.
- **A declared non-`$` interface is preserved on the generated class** (#1067 /
  #1070), and the base-interface signatures are guarded by a test (#1062).
- Lockstep release with `zorphy` 3.8.2; no API change in this package.

## [3.8.1] - 2026-12-13

### Changed

- **The archetype bases are memberless again, so a part generated before
  3.7.0 still implements them.** The 3.7.0 wire surface added abstract
  `toWire()` / `intentDigest()` members to the bases, which made every part
  generated by an earlier minor abstract-by-missing-member. The wire
  capability is now an opt-in interface, the base-typed call is restored as an
  extension, and the lockstep consumer gate pins a real pre-3.7.0 part (#1056).
  A consumer that already regenerated keeps working unchanged.

