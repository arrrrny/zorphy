## [3.8.0] - 2026-12-13

### Added

- **`zorphyWireMaxDepth`** — the recursion bound
  `ZorphyPolymorphicBase.toWire` applies when its caller names no `maxDepth`,
  as a named public constant instead of a literal repeated on the declaration.
  The default on the declaration and any implementation that mirrors it name
  this constant, so the number has one home and a consumer can narrow it per
  call. Additive: existing calls are unaffected.

### Changed

- The `@Deprecated` notices on `Patch`, `MergeMode` and `MergeOrchestrator` are
  now pinned by tests — the replacement they name and the `3.9.0` removal
  version are a release plan made visible to consumers, and a drift in them is
  no longer silent. No runtime change.

## [3.7.0] - 2026-12-12

### Changed

- `ZorphyScalarKeyAccess` is kept through `3.7.0` (so a `2.5.1` repository
  compiles at every step of a step-by-step codemod) and is scheduled for
  removal in `3.8.0`; its doc now records that schedule (#1021).

## [3.6.2] - 2026-12-12

### Changed

- Lockstep release with `zorphy` 3.6.2; no API change in this package.

## [3.6.1] - 2026-12-12

### Changed

- Lockstep release with `zorphy` 3.6.1; no API change in this package.

## [3.6.0] - 2026-12-11

### Changed

- Lockstep release with `zorphy` 3.6.0; no API change in this package.

## [3.5.0] - 2026-12-11

### Added

- **Element-level collection deltas in a patch (#1001).** A `ZorphyPatch` field of
  a collection kind carries the field's own delta instead of a whole new value,
  and `PatchValue.changedPaths` reports the ELEMENT pointers a delta touches.

### Changed

- **`ZorphyPatch.conflictingPaths` compares at JSON-pointer token boundaries
  (#846).** A whole-value replacement (`/offers`) conflicts with an element edit
  beneath it (`/offers/offer-42`); two edits of different elements are disjoint
  and compose without a conflict.

### Note

- `3.4.0` shipped `@ZorphyIndex` (#996) and the typed composite principal key
  record (#997) but predates the patch-delta API the current generator emits
  against; `3.5.0` publishes it, so a resolver can never pair the new emitter
  with an annotation that lacks the members its output calls.

## [3.4.0] - 2026-12-11

### Added

- **`@ZorphyIndex` (#996)** and the typed composite principal key record (#997).

## [3.3.9] - 2026-12-11

### Change
- The version banner follows the pubspec again: packageVersion is bumped with the manifest (#1005)

## [3.3.8] - 2026-12-11

### Change
- Parity release with `zorphy` 3.3.8 (the enum wire-kind fix in the patch codec).

## [3.3.7] - 2026-12-11

### Change
- mutation-ratchet survivors, annotation hint pins and the CLI version banner

## [3.3.6] - 2026-12-10

### Changed
- Lockstep release with `zorphy` 3.3.6; no API change in this package.

### Fixed
- `lib/src/patch_wire/op_decode.dart` is `dart format` clean. It was not, and
  the mutation sweep's own format step runs over this package, so every shard
  aborted with `Running the test commands failed with unmodified code` before
  its first mutant.

## [3.3.5] - 2026-12-10

### Changed
- Lockstep release with `zorphy` 3.3.5; no source change in this package.

## [3.3.4] - 2026-12-10

### Changed

- **`ZorphyEntityDescriptor.fromWire` carries the wire mode (#892).** The
  interface method is now
  `fromWire(Map<String, Object?> raw, {ZorphyWireMode mode = ZorphyWireMode.tolerant})`,
  so a persistence adapter holding only a descriptor can request strict
  decoding. This is **source-breaking for external implementers** of this
  `abstract interface class`: an override written as
  `fromWire(Map<String, Object?> raw)` no longer satisfies the interface and
  must accept the named `mode` parameter (forwarding it to the entity's static
  decoder).

### Fixed

- **The `ZorphyScalarKeyAccess` shim names its failure modes and is
  deprecated toward the composite-safe API (#962).** An empty identity now
  reports "declares no principal key" instead of "composite principal key ()",
  and `principalKeyOf` raises a named `UnsupportedError` for a field without a
  value extractor or a null key value instead of a null-check/`TypeError`. Both
  members carry `@Deprecated` pointing at `principalKeyFields` / `encodeKey` /
  `keyDigest`, and the extension documents that it resolves on the STATIC type
  (a base-typed reference reads `principalKeyFields`, not a subtype's
  `principalKeyField` override).
- **The base descriptor's scalar accessors are source-compatible again
  (#955).** 3.3.3 moved `principalKeyField` / `principalKeyOf` off
  `ZorphyEntityDescriptor<T>` onto `ZorphySingleKeyDescriptor<T>` in a PATCH
  release, so every generic caller typed on the base stopped compiling (a
  published kernel among them). The `ZorphyScalarKeyAccess` extension restores
  both call sites on the base type: a scalar identity answers exactly as
  before, and a composite one throws a named `UnsupportedError` instead of
  reading half an identity. New code should use `principalKeyFields` /
  `encodeKey` / `keyDigest`.
- `_setEquals` reported a false positive when a `Set` held one nested collection
  and an identity-distinct copy of its contents: the `==` fast path satisfied the
  shared member without consuming it, the copy then deep-matched the same member,
  and the set's other member was left unmatched. The verdict then depended on the
  argument order and disagreed with the unordered deep hash. The fast path now
  consumes the member it matched, exactly as the deep scan consumes its own.
  Published release history below is unchanged.

## [3.3.3] - 2026-12-10

### Added

- **Composite principal keys (#843).** `@ZorphyEntity(principalKey: [#sellerId,
  #sku])` names an ORDERED multi-field identity; a single symbol keeps its exact
  v2 meaning (`#id` is `[#id]`). The generated descriptor gains
  `principalKeyFields` (declaration order), `encodeKey` (field name → value — the
  map a link frame or outbox entry carries), `validateKey` (one
  `FieldViolation('/sellerId')` per missing component, `BoundaryOk` otherwise),
  `keyDigest` (length-prefixed, order-bound, **never** `String.hashCode`, so it
  is stable across isolates and runs) and `keyComponent`. `principalKeyField` /
  `principalKeyOf` move to `ZorphySingleKeyDescriptor<T>`, so a caller that
  assumes one key on a composite entity is a COMPILE error instead of a runtime
  surprise. `zorphy create --principal-key sellerId,sku` scaffolds the composite
  form, the mock seeder seeds every component (a key is never null in mocks), and
  `zorphy validate` reports `ZORPHY_E006` when a multi-field identity is modelled
  as one concatenated `String`, with the composite form as its fix.
### Changed (BREAKING)

- **`ZorphyEntityDescriptor<T>` is a source-breaking interface change
  (#843).** `principalKeyField` / `principalKeyOf` move off the base interface
  onto the new `ZorphySingleKeyDescriptor<T>`, and the base gains the required
  `principalKeyFields`, `encodeKey`, `validateKey`, `keyDigest` and
  `keyComponent` members. An external implementation of the interface stops
  compiling, and a generic caller of `principalKeyOf` on the base type breaks.
  This needs a MAJOR version bump, not a minor one.

## [3.3.1] - 2026-12-07

### Change
- gate adapter gains the census and shard-plan passthrough (--measure-weights, --weights, --emit-shard-plan, --list-scope), matching the zuraffa_core adapter; zuraffa_mutation_gate ^0.5.0

## [3.3.0] - 2026-12-07

Released in lockstep with `zorphy` 3.3.0. No API change in this package.

## [3.2.2] - 2026-12-07

Version-locked with `zorphy` 3.2.2 and `zorphy_migrator` 3.2.2. No API change in
this package; the release adds test rows to the contract suite `zorphy` emits.

## [3.2.1] - 2026-12-07

Version-locked with `zorphy` 3.2.1 and `zorphy_migrator` 3.2.1. No API change in
this package: the release only reshapes the contract suite `zorphy` emits, whose
assertions still read `FieldViolation.path` / `expected` / `actual` / `code`.

## [3.2.0] - 2026-12-07

Version-locked with `zorphy` 3.2.0 and `zorphy_migrator` 3.2.0. No API change in
this package. The `FieldViolation` shape (`path`, `expected`, `actual`, `code`)
is unchanged; the new contract suite in `zorphy` asserts against those fields
directly.

## [3.1.0] - 2026-12-06

Version-locked with `zorphy` 3.1.0 and `zorphy_migrator` 3.1.0. Breaking
change: the SDK floor is raised to `>=3.13.0 <4.0.0` (was `>=3.12.0`) (#810).
No API change in this package.

## [3.0.5] - 2026-12-06

Version-locked with `zorphy` 3.0.5. One behaviour fix: generated value equality
for a collection field is now deep at every level.

### Fixed

- `ZorphyCollections.equals` / `ZorphyCollections.hash` — the pair every
  generated `operator ==` and `hashCode` routes a collection field through —
  forwarded to the SHALLOW patch-diff helpers. Their map and list branches
  compare a nested value with `!=`, i.e. by identity, so a field holding a
  nested collection was never value-equal: a `Map<String, Object?>` payload
  carrying `{value: {receipt: r1}}` printed identically and compared unequal
  straight after a JSON round trip, and `value == value.copyWith()` failed for
  a nested structure. The entry point now compares and hashes deeply, and the
  comparator gained the `Set` branch the shallow helper had (a set of rebuilt
  nested collections compared by identity before, and `Set.contains` hashes by
  `==`). Equal values hash equal again.
- The shallow pair (`zorphyCollectionEquals` / `zorphyCollectionHash`) is
  UNCHANGED: it still backs the patch-diff emitters, where comparing the outer
  layer is what a diff wants and a nested difference degrades to a conservative
  extra op rather than a wrong answer.

## [3.0.4] - 2026-12-05

Version-locked with `zorphy` 3.0.4. One behaviour fix in `patch_wire.dart`, no
annotation change: no argument is renamed, added or removed, and the generated
surface is unchanged.

### Fixed

- A violation re-pathed by `ZorphyPatchWire` keeps its `code`: the re-pathed
  `FieldViolation` copies `violation.code` instead of dropping it, so a coded
  diagnostic survives the `/ops` → field-path rewrite.

### Changed

- The patch envelope's ops read drops a branch that could not be reached — a
  `containsKey` guard already returned before it — with no behaviour change.
- `_hasValidIsoCalendar`'s matcher no longer consumes a fractional-second group
  it never read; the regex is not end-anchored, so the match set is unchanged.

## [3.0.3] - 2026-12-03

Version-locked with `zorphy` 3.0.3. No annotation or lib change: no argument is
renamed, added or removed, and the generated surface is unchanged. The release
carries the re-landed `lib/src/patch.dart` kill set (mutation row 52), which is
test-only.

## [3.0.2] - 2026-12-03

Version-locked with `zorphy` 3.0.2. No annotation change: no argument is
renamed, added or removed, and the generated surface is unchanged.

## [3.0.1] - 2026-12-02

Restored here: 3.0.1 was published to pub.dev without a changelog entry, tag or
GitHub release on `master`. The entry below is the published package's own
record.

### Changed

- Carries the annotation side of the `schemaVersion` wire envelope (issue
  #542). The annotations themselves are unchanged: no argument is renamed and
  no annotation is removed.

## [3.0.0] - 2026-11-30

### Change
- Release 3.0.0

## [3.0.0-dev.10] - 2026-11-30

### Added
- **100% mutation merge gate (#423, AC3 of #415).** A PR that touches the runtime-scope lib sources must now carry mutation evidence that kills 100% of the runtime mutants: the `mutation_gate` CI job (ci.yaml + dart.yml) regenerates the scoped sweep (`zorphy/mutation-scope.xml` — the `test/runtime` scope fixed by #395) and `scripts/mutation_gate.sh` fails closed below 100%, reading the xunit report's totals. A missing/stale/gapped report is a gap, never an assumption. Together with the TDD artifact gate (#392) this makes the 100% TDD gate mechanical, unblocking the `3.0.0-dev.10` publish (#397).

### Removed
- **The agent annotation family is gone: `@AgentTool`, `@AgentRisk`, `@AgentInternal`, `@AgentExclude`, `@AgentToolParam`, `@AgentDirective` and `AgentRiskTier` were deleted with `lib/src/agent_annotations.dart`.** They have been dead since the v3 migration gate (#233) removed `agent_directive_generator.dart` and the `AgentDirective` model: the annotations still exported and their doc comment still promised an `AgentDirective` const in the generated `.zorphy.dart`, but no generator read them and no test covered them, so every consumer that annotated a class was silently ignored. Replacement path: none — the v3 archetype surface (`@ZorphyEntity` / `@ZorphyValue` / `@ZorphyUnion` / `@ZorphyIntent` / `@ZorphyState`) is the only class annotation API; an agent/MCP exposure layer belongs in the consuming plugin, not in the annotation package. Deleting a module under `lib/src/` is acknowledged here per the #358 tree-diff guard.

### Change
- **SDK floor raised to `>=3.12.0 <4.0.0` (was `>=3.11.0`) (#365).** Moves with `zorphy` / `zorphy_migrator`: the 3.11.0 floor was unsatisfiable for the generator's build/test workflow (`json_serializable` 6.15 needs `sdk: ^3.12.0`, and the 3.11-compatible 6.14 caps `analyzer` below the `^14.0.0` `zorphy` requires). 3.13.3 and stable stay supported.

## [3.0.0-dev.8] - 2026-11-28

### Change
- lib/src tree-diff release guard (#358); cost_guards self-skip under host overload (#359); carries public merge API export from dev.7, unblocks zuraffa#2216

## [3.0.0-dev.7] - 2026-11-28

### Change
- restore smart-merge module (#348/#355); ban Impl class/file names (#341); unblocks zuraffa#2212

## [3.0.0-dev.6] - 2026-11-28

### Change
- concrete-enum toJson fix (#336); collection diff equality + nested-nullable decode (#339); enterprise remediation + hygiene

## [3.0.0-dev.5] - 2026-11-27

### Change
- ZorphyNested, fromJson/toJson aliases, enum boundary wire, colocated .zorphy.dart (retires _br_), wire-capability matrix, stacked-PR integrity, clean-checkout release gate
- Added exported `zorphyCollectionEquals` / `zorphyCollectionHash` runtime helpers and the `ZorphyPatchAlgebra` extension for three-way patch operations

## [3.0.0-dev.4] - 2026-11-27

### Change
- ZorphyField.asObject erasure + static registry (#301), ZorphyNested (#303), union factory fixes, autoId removal (#300)

## [3.0.0-dev.3] - 2026-11-26

### Documentation (#275, ZRP-006)

- No change to the exported annotation surface in this release: the dev.3
  additions (#271 redirecting union factories, #272 codec-parameterized generic
  `toWire` / `fromWire`, #273 nullable generic parameters) are emitted by the
  `zorphy` generator, not declared here. The v3 archetype annotations these
  forms build on (`@ZorphyEntity` / `@ZorphyValue` / `@ZorphyUnion` /
  `@ZorphyState` / `@ZorphyIntent`) are unchanged. The README and website
  documentation pass (#275) records the dev.3 forms.

## [3.0.0-dev.2] - 2026-11-26

### Changed (BREAKING — v3.0.0)

- **Legacy annotation surface removed (#233).** `@Zorphy`, `@Zorphy2`,
  `ZorphyPreset`, `ZorphyKind`, `ZValueObject`, `ZorphyNamedConstructor`,
  `ZorphyX` and every `generate*` constructor toggle are gone, along with the
  `getGenericToJsonFn` / `getFromJsonToGenericFn` helpers. The v3 archetypes
  (`@ZorphyEntity` / `@ZorphyValue` / `@ZorphyUnion` / `@ZorphyState` /
  `@ZorphyIntent`) are the only class annotations, and none carries a codegen
  toggle.
- **Dependency gate reconciled (#175, #176).** The #176 zero-external-dependency
  goal is met except for two runtime requirements recorded as a reviewed
  amendment in #175: `crypto` (the SHA-256 intent-digest requirement, #189, the
  stdlib cannot provide) and `json_annotation` (`@JsonKey` is the v3 field-level
  wire annotation the generator reads by name and the migrator emits — it is
  re-exported so the documented single `zorphy_annotation` import resolves it).
  `collection` is replaced by a local `ListEquality` / `MapEquality` shim
  (`src/equality.dart`); the `meta` / `quiver` re-exports and dependencies are
  removed.

### Added

- **Three-way merge primitives on `PatchBase` (#248).** `PatchBase` (the base
  every generated `<Name>Patch` extends) gains `Set<String> get changedPaths`
  (the JSON pointers a patch touches, expanding a carried `PatchNested` to its
  leaf paths), `Set<String> conflictingPaths(PatchBase other)` (the exact
  intersection of two patches' changed paths) and `composePatches(next)` (an
  alias of `compose`). `ZorphyPatchWire.listValue<E>` decodes an atomic list
  field's bare JSON array, all-or-nothing like `listDelta`.
- Patch wire codecs (#192): `ZorphyPatchWire` is the total decode layer a
  generated patch `fromWire` calls. Every read is an `is` test, so a corrupt
  payload becomes a `FieldViolation` at a JSON pointer instead of a thrown
  `TypeError`/`CastError`; `as` / `asDouble` / `asDateTime` / `enumByName` /
  `asObject` decode one value each, and `listDelta` / `mapDelta` decode a
  collection delta ALL-OR-NOTHING (a single bad step fails the field rather
  than silently dropping that step). `enumByName` matches a value by NAME,
  never by index, so inserting an enum member cannot re-point a wire message;
  `as` takes `nullable: true` for a field whose `null` is a deliberate clear.
  The polymorphic envelope keys (`entityType`, `patchKind`,
  `principalKey`, `ops`) are named here, and `opsOf` / `opsPathOf` accept a
  bare `toWire()` map and an envelope alike, reporting a violation under
  `/ops/<field>` when the caller sent an envelope.
- `boundary.dart` is exported from `package:zorphy_annotation/zorphy.dart`,
  the surface generated code imports, so an emitted `fromWire` can name
  `ZorphyBoundaryResult` without a second import (#192).

- Collection delta patches (#183): `ListPatchDelta<E>` and
  `MapPatchDelta<K, V>` carry an ordered sequence of `ListPatchOp` /
  `MapPatchOp` steps and implement the full v3 algebra — minimal `diff`
  (no op for an unchanged collection, one op per appended/removed/edited
  element or put/removed key), fold-ordered `apply` that never mutates,
  concatenating `compose`, round-tripping `invert`, and `toWire` rendering
  each step as a descriptor. Both also implement the legacy `Patch<T>` arm,
  which is how a generated `patchWith` applies them.
- `PatchNested` implements `Patch<Sub>` as well as `ZorphyPatch<Sub>`, so a
  parent patch's carried nested patch resolves through the same legacy arm,
  and gained `invertNested(before)` for inverting a carried sub-patch (#183).

- `PatchBase` is const-constructible through `PatchBase.empty()`, which backs
  the generated `<Name>Patch.empty()` constructor: the empty patch is the
  allocation-free neutral element of `compose` and `apply` returns its target
  unchanged (#182).

- The v3 patch algebra: `ZorphyPatch<T>` (`isEmpty` / `isNotEmpty`, `apply`,
  `compose`, `invert`, `toWire`) with its laws documented on the interface,
  plus the field-level shapes it composes with — `PatchValue<V>`
  (`unchanged` / `set`), `PatchNested<Sub, SubPatch>`, `ListPatchOp<E>`
  (`replaceAll` / `append` / `removeAt` / `updateAt`) and
  `MapPatchOp<K, V>` (`replaceAll` / `put` / `remove`) (#181). Every op
  returns a fresh collection and never mutates its input.
- The five v3 archetypes, all zero-toggle: `ZorphyEntity` (`principalKey`),
  `ZorphyState`, `ZorphyUnion`, `ZorphyIntent` (`replaySafe`, required) and
  `ZorphyValue`, plus the marker interfaces `ZorphyEntityBase<Id>`,
  `ZorphyStateBase`, `ZorphyUnionBase`, `ZorphyIntentBase`, `ZorphyValueBase`
  and the shared `ZorphyPolymorphicBase` (#175, #176). A class is annotated
  with exactly one archetype; polymorphism is declared through `discriminator`
  (default `'kind'`) and `explicitSubTypes`.
- `ZorphyMock` — a field-level seed hint, not a toggle — and
  `ZorphyMockPresets`, the reserved `preset` names (`email`, `uuid`, `price`,
  `url`) as constants so a consumer and the generator share one closed set.
- `ZorphyLens<S, V>` — a typed, JSON-Pointer-addressed lens (`path`, `get`,
  `set`) with `then` composition, so a consumer can subscribe to or update one
  nested field with full static type safety (#185).

### Changed

- Wire-codec hardening from the #215 review, all still inside the Unreleased
  codec: `asDateTime` rejects a `DateTime.tryParse` normalization (an invalid
  calendar component is now a violation); `asNum` keeps an `int` intact for a
  declared `num` field; violation paths use RFC 6901 tokens (`/tags/ops/0`,
  `/scores/a~1b`); a decoded delta preserves successful `null` operands and
  checks required members; negative and known-out-of-range list indices are
  rejected before `apply` can throw `RangeError`; and a map delta's step list
  is no longer keyed by `ops`, so a literal map key named `op` or `ops`
  round-trips. `PatchWireSet` is the unambiguous explicit-set spelling and
  `PatchWireReplacement` marks a whole-value nested replacement.
- `ZorphyNamedConstructor` is removed. No library in this package declares or
  exports it, so code that uses `@ZorphyNamedConstructor` must be migrated.
- SDK floor raised to `>=3.11.0` to match what the tracked lockfile resolves
  and what `zorphy` / `zorphy_migrator` already declare. `dartx` dropped: it
  had no reference in this package. The package also gains its first dev
  dependency, `test`, for the archetype suite in `test/annotations_test.dart`
  (previously its tests ran from the `zorphy` package only).

### Change

- Version synced with `zorphy` 3.0.0. The 3.0.0 breaking change in this
  package is the removal of the legacy annotation surface (see Changed above),
  alongside the generator's shared-part output layout (`lib/_br_/`). Consumers
  on the pre-v3 surface must first set their dependency to `^3.0.0` and run
  `dart pub get`, then run the `zorphy:migrate_v3` codemod (which ships with
  v3) before upgrading.

## [2.5.0] - 2026-11-16

### Change

- Version synced with `zorphy` 2.5.0 (no annotation API changes).
- No constraint changes: `zorphy_annotation` keeps its own `>=3.8.0` SDK floor
  because its dependency set (collection, dartx, json_annotation, meta,
  quiver) resolves there. Consumers of `zorphy` inherit `zorphy`'s
  `>=3.11.0` floor, which is the binding minimum for the generator's
  dependency set.

## [2.4.6] - 2026-11-15

### Change

- Version synced with `zorphy` 2.4.6 (no annotation API changes — formatting only)

### Style

- Mechanical `dart format` of drifted sources, e.g. `query/filter.dart` (#150)
- `meta` constraint normalized to caret form `^1.17.0` — same `>=1.17.0 <2.0.0` range

## [2.4.5] - 2026-11-10

### Change

- Version synced with `zorphy` 2.4.5 (no annotation API changes in this release; generator-side fixes #142 and #148 ship in `zorphy`).

## [2.4.4] - 2026-10-20

### Change

- Version synced with `zorphy` 2.4.4 (no annotation API changes in this release).

## [2.4.3] - 2026-09-18

### Change

- Version synced with `zorphy` 2.4.3 (no annotation API changes in this release).

## [2.4.2] - 2026-09-18

### Change

- Version synced with `zorphy` 2.4.2 (no annotation API changes in this release).

## [2.4.1] - 2026-09-18

### Change

- Version synced with `zorphy` 2.4.1 (no annotation API changes in this release).

## [2.4.0] - 2026-09-13

### Change

- Version synced with `zorphy` 2.4.0 (no annotation API changes in this release).

## [2.3.1] - 2026-08-27

### Change

- Version synced with `zorphy` 2.3.1 (no annotation API changes in this
  release).

## [2.3.0] - 2026-08-23

### Feat

- Added `equalityExcludes` to `@Zorphy`, `@Zorphy2`, and `ZorphyX` for excluding selected fields from generated equality, lean JSON, and comparison surfaces.
- Added agent annotations: `@AgentTool`, `@AgentRisk`, `@AgentInternal`, `@AgentExclude`, and `@AgentToolParam`.
- Added `@ZorphyNamedConstructor` support for custom constructor bodies.

## [2.2.0] - 2026-08-21

### Change

- Version synced with `zorphy` 2.2.0 (no annotation API changes in this
  release).

## [2.1.1] - 2026-08-21

### Change

- Version synced with `zorphy` 2.1.1 (no annotation API changes in this
  release).

## [2.1.0] - 2026-08-03

### Feat

- Added `MergeMode` enum (`smart` / `force`) for future per-class merge
  control — re-exported from `zorphy_annotation.dart` for consumer access

### Change

- SDK constraint aligned to `>=3.8.0 <4.0.0` (matches `zorphy` package)
- Version synced with `zorphy` 2.1.0

## [2.0.0] - 2026-08-16

### Feat

- `@Zorphy(autoId: true)` — auto-generated identity: the generated
  concrete constructor's `id` parameter is optional and defaults to a
  fresh `Uuid().v4()` at construction time (zuraffa#307 — entities like
  `ChatMessage` / `TelemetryEvent` no longer need callers to supply ids).
  The annotated class declares `String get id;` and the library imports
  `package:uuid/uuid.dart`.
- `ZorphyKind` (`entity` / `valueObject`) on `@Zorphy`/`@Zorphy2` plus the
  `@ZValueObject` const alias — marks a class as an immutable composition
  type with no identity. Codegen (equality, copyWith, JSON) is unchanged;
  the kind is consumed by the zfa `make` pipeline to skip root plugins.
- `ZorphyX` interface extended with `kind` and `autoId` getters.

## [2.1.0] - 2026-08-03

### Feat

- Added `MergeMode` enum (`smart` / `force`) for future per-class merge
  control — re-exported from `zorphy_annotation.dart` for consumer access

### Change

- SDK constraint aligned to `>=3.8.0 <4.0.0` (matches `zorphy` package)
- Version synced with `zorphy` 2.1.0

## [2.0.0] - 2026-07-30

### Break

- All feature flags on `@Zorphy`/`@Zorphy2` are now `bool?` (default `null` = inherit from preset). Source-compatible for named-argument use; the resolved semantics are unchanged for defaults
- `ZorphyX.generateFilter` getter type changed `bool` → `bool?`

### Feat

- New `ZorphyPreset` enum (`lean` / `standard` / `full`) and `preset` parameter on both annotations (default `standard`, reproducing 1.9.0 output)
- New flags: `generateCopyWith`, `generatePropertyHelpers`, `generateEqualsToString`, `generateChangeTo`
- `@zorphy2`/`Zorphy2` deprecated — the generator is single-pass since 2.0; the alias behaves identically and will be removed in a later major

## [1.9.0] - 2026-07-21

### Break

- Removed `ZorphyJsonHelper` and `ZorphyJsonCastError` classes — no longer used; JSON deserialization is now fully handled by `json_serializable`'s native `checked: true` generation
- Removed `export 'src/json_helper.dart'` and `export 'src/json_cast_error.dart'` from `zorphy.dart`

## [1.8.10] - 2026-07-21

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.9] - 2026-07-21

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.8] - 2026-07-21

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.7] - 2026-07-21

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.6] - 2026-07-20

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.5] - 2026-07-20

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.4] - 2026-07-20

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.3] - 2026-07-20

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.2] - 2026-07-20

### Change
- Sync version with zorphy package for consistent release numbering

## [1.8.1] - 2026-07-20

### Feature

- Added `ZorphyJsonCastError` and `ZorphyJsonHelper` classes for shared safe JSON casting with field-level error messages

## [1.8.0] - 2026-07-20

### Change
- Sync version with zorphy package for consistent release numbering

## [1.7.1] - 2026-05-02

### Change
- Release 1.7.1

## [1.7.0] - 2026-04-30

### Change
- Upgrade to analyzer 13 and update dependencies

## [1.6.9] - 2026-04-27

### Change
- Revert property helper generation to ownFields and fix automated publishing flow

## [1.6.8] - 2026-04-27

### Change
- Streamline release process and fix PropertyHelpers extension generation for inherited fields

## [1.6.7] - 2026-04-06

### 
- 

## [1.6.6] - 2026-04-05

### Feature
- Added `PatchBase` class to centralize JSON serialization for leaner patch generation.

## [1.6.5] - 2026-04-01

### Change
- Analyzer 12 compabilities

## [1.6.4] - 2026-02-15

### Fix
- Have to upgrade Analyzer package due to bug in 10.0.0

## [1.6.3] - 2026-02-15

### Fix
- downgraded annotation dependency to meta 1.17

## [1.6.2] - 2026-02-15

### Fix
- works with analyzer 10.0.0 that dont require meta 1.18

## [1.6.1] - 2026-02-15

### Change
- Refactored CLI code to be more robust and consumable

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.5.8] - 2026-02-14

### Fix
- Nonsealed classes with explicit subtypes can have their own fromJson

## [1.5.7] - 2026-02-14

### Fix
- Modified skip logic in `getProperties()` to not skip fields that exist in both parentFields and ownFields (overridden fields)
- Prevents duplicate `@override` annotation when source already has it
- Constructor generation `isParentField` check now excludes fields in ownFields so overridden fields use `this.field` syntax
- Added `_getCovariantFields()` helper to detect fields where class type differs from interface type
- `getInterfaceCopyWithMethods()` now uses class field types (not interface types) for parameters and adds covariant where needed
- `getInterfaceCopyWithFnMethods()` now uses class field types for parameters

## [1.5.6] - 2026-02-14

### Chore
- Updated docs and created docusaurus website
- Create public constructors by default and only create private when hidden

## [1.5.5] - 2026-02-13

### Fix
- Fixed null type issue on custom toJson

## [1.5.4] - 2026-02-13

### Change
- Allow hybrid serialization with json_serializable for generic field types

## [1.5.3] - 2026-02-13

### Fix
- Fixed JsonKey and other annotations not being caught due to Analyzer 10 changes

## [1.5.2] - 2026-02-12

### Fix
- Updated copyWith generation to use a sentinel parameter pattern, preserving non-nullable fields while allowing explicit nulls for nullable fields

## [1.5.1] - 2026-02-11

### Fix
- Fixed issue with nested entity

## [1.5.0] - 2026-02-09

### Feat
- Added property helpers extension

## [1.4.1] - 2026-02-09

### Chore
- Bumped example versions

## [1.4.0] - 2026-02-07

### Feat
- Added [feature description needed]

## [1.3.4] - 2026-02-07

### Fix
- Referencing issues

## [1.3.3] - 2026-02-07

### Fix
- Upgraded dependencies

## [1.3.2] - 2026-02-06

### Fix
- Analyzer compatibility improvements

## [1.3.1] - 2026-02-06

### Fix
- Improved type handling

## [1.3.0] - 2026-02-06

### Changed
- Updated to new Zorphy API

## [1.2.1] - 2026-02-05

### Chore
- Updated test dependency

## [1.2.0] - 2026-02-05

### Chore
- Downgraded analyzer version to match latest Flutter SDK

## [1.1.1] - 2026-02-05

### Fix
- Fixed copyWith method name generation

## [1.1.0] - 2026-02-05

### Change
- Fixed edge case where a class extends a sealed class and implements another class causing parameters not passed in super constructor

## [1.0.0] - 2026-02-04

### Added
- Initial release of zorphy_annotation package
- Core `@Zorphy()` annotation with full configuration support
- `generateJson` option for JSON serialization
- `generateCompareTo` option for diff generation
- `generateCopyWithFn` option for function-based copyWith
- `explicitSubTypes` option for sealed class hierarchies
- Support for generic type parameters
- Support for nested object patching
- Support for self-referencing types
- Support for multiple inheritance via interfaces
- Support for enum fields
- Support for constant constructors
- Full TypeScript-style type safety

### Features
- Immutable data class generation
- Automatic constructor generation
- Smart copyWith methods
- Advanced patching system with fluent API
- JSON serialization with lean JSON option
- Sealed classes with polymorphic serialization
- Multiple inheritance support
- Generic class support
- Enum integration
- Self-referencing type support
- Comparison and diff generation
- Equality and hashCode generation
- ToString generation
- Type-safe field enums

### Documentation
- Comprehensive README with examples
- Quick start guide
- Feature reference
- Real-world usage examples

[Unreleased]: https://github.com/arrrrny/zorphy/compare/annotation-v3.3.1...HEAD
[1.5.6]: https://github.com/arrrrny/zorphy/compare/v1.5.5...v1.5.6
[1.6.1]: https://github.com/arrrrny/zorphy/compare/annotation-v1.5.6...annotation-v1.6.1
[1.5.5]: https://github.com/arrrrny/zorphy/compare/v1.5.4...v1.5.5
[1.5.4]: https://github.com/arrrrny/zorphy/compare/v1.5.3...v1.5.4
[1.5.3]: https://github.com/arrrrny/zorphy/compare/v1.5.2...v1.5.3
[1.5.2]: https://github.com/arrrrny/zorphy/compare/v1.5.1...v1.5.2
[1.5.1]: https://github.com/arrrrny/zorphy/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/arrrrny/zorphy/compare/v1.4.1...v1.5.0
[1.4.1]: https://github.com/arrrrny/zorphy/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/arrrrny/zorphy/compare/v1.3.4...v1.4.0
[1.3.4]: https://github.com/arrrrny/zorphy/compare/v1.3.3...v1.3.4
[1.3.3]: https://github.com/arrrrny/zorphy/compare/v1.3.2...v1.3.3
[1.3.2]: https://github.com/arrrrny/zorphy/compare/v1.3.1...v1.3.2
[1.3.1]: https://github.com/arrrrny/zorphy/compare/v1.3.0...v1.3.1
[1.3.0]: https://github.com/arrrrny/zorphy/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/arrrrny/zorphy/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/arrrrny/zorphy/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/arrrrny/zorphy/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/arrrrny/zorphy/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/arrrrny/zorphy/releases/tag/v1.0.0
