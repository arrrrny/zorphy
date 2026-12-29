## [Unreleased]

### Changed

- **Removed dead v2 string-concatenation codegen and the analyzer-13
  cross-import detector (#1464)**: deleted `lib/src/helpers/patch_class.dart`
  (`getPatchClass`, v2 `List<String>`-join emission — superseded by the v3
  polymorphic patch emitter in `lib/src/emission/polymorphic_patch_emitter/`),
  the `getDistinctFields`/`getEnumPropertyList` helpers, and
  `lib/src/analysis/cross_entity_import_detector.dart` (dead v2 helper, zero
  `lib/` callers, references analyzer 13 and the retired v2 `../x/x.dart`
  layout — removed with no live replacement). Removed their now-orphaned test
  coverage. Audited but intentionally retained: `lib/src/common/classes.dart`
  and `lib/src/common/name_type.dart` (core symbols are live — 54 `lib/` and
  112/263 test references), `lib/src/cli/entity_creator/creation_helpers.dart`
  (`_packageRelativeOutputDir` is called from `cli/entity_creator.dart:69`),
  and `UpdateCheckResult.statusCode` (public API, outside this cleanup's scope.)

### Removed

- Dead v2 scripts (`zorphy/publish.sh`, `zorphy_annotation/publish.sh` — which
  bypassed the monorepo lockstep gates — `zorphy/fix_test.sh`,
  `zorphy/test_cli.sh`, `zorphy/test_cli_nested_objects.sh` — which invoked
  removed CLI flags, and `zorphy/build_mcp.sh`, duplicated by
  `scripts/build-binaries.sh`) plus `zorphy/MEMORY_OPTIMIZATION.md` and the
  empty `SharedResources` busy-wait singleton in
  `lib/src/mcp/zorphy_mcp_server.dart`, and the retired
  `.workarounds/crosslib-final-class-extends/` + `.workarounds/from-json-nested-entities/`.
- Stale doc comments: `scripts/check_version_sync.sh` (pre-#1226 two-pin text),
  `zorphy/lib/zorphy_cli.dart` (claimed analyzer-free despite exporting
  `project_validator.dart`), and `AGENTS.md` §3.9 (claimed
  `zorphy_migrator/lib/src/rewriter.dart` had no test — it has one).
## [3.11.8] - 2026-12-29

### Fixed

- **Cross-library sealed hierarchies and abstract bases compile under Dart 3**:
  cross-library bases emit `copyWith`/stubs instead of `fromTrusted`, with
  foreign-intermediate ancestry, patch/descriptor consistency, and mock-arm
  leaf emission repaired (#1383, #1391, #1399, #1401).
- **`fromJson` generates nested entities and emits `Object?` (not `dynamic?`)
  for nulls (#1385).**
- **`CopyWith` interface sentinel default for null-clearing calls (#1387).**
- **ImportResolver emits umbrella imports for `$`-prefixed field types and
  preserves relative imports for local forward references (#1421, #1422).**
- **Emitter dead-code cleanups**: no unused `boundT` helper on the
  `descriptorFor` dispatch path (#1397, #1398, #1400), no dead
  `_boundaryDescribe` helper on leafless root/intermediate parts (#1415,
  #1416), and no redundant `zorphy_annotation` import for consumers on
  `zuraffa_core >= 8.0.0-dev.68` (#1418, #1419).

### Changed

- `zorphy_query_predicates.dart` is split into `<=450`-LOC parts (#1371).
- `zorphy/api.txt` records the `EntityCreator.coreVersion` getter and the
  optional `coreVersion` parameter on `generateSubtypeFiles` (#1418/#1419).
- Shared dev dependencies move to `zuraffa_ci` ^1.5.12 and
  `zuraffa_mutation_test` ^2.0.8.

## [3.11.7] - 2026-12-27

### Change
- Carry the #1372 emitter fix: generated parts honor the consumer's `trailing_commas`/language version, so `List.unmodifiable([...])` emits gate-canonical at langver 3.11 instead of collapsing (#1372 via #1376/#1381)
- Resolve the consumer `analysis_options` in the build-context asset path (#1379 via #1381)

## [3.11.6] - 2026-12-27

### Change
- Release 3.11.6
- Format generated parts at the consumer's language version, reversing the
  >=3.13 floor from 3.11.5 (#1366)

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

- **Typed wire codec tables for intent and union families (#1188).** `zorphy_annotation` exposes `ZorphyWireCodecEntry` and `ZorphyWireCodecTable`; the generator emits one `<Root>WireCodecs` table per family root, reusing the existing leaf `toWire`/`fromWire` codecs. Unknown type names, unregistered values, and rejected wire maps answer `null`. Acceptance follow-up hardened the generated patch and runtime paths (#1194).

### Fixed

- **Patch codecs support wire types outside their hierarchy (#1183).** Custom wire types now decode through `fromWire` and encode through `toWire`, including nested collection elements and map values, with violations re-pathed to the owning field.
- **Patch deltas and intent digests handle structured values correctly (#1206).** List/map deltas use deep equality instead of identity-sensitive `==`; intent digest canonicalization rejects excessive depth and cycles and normalizes `-0.0` to `0.0` while preserving the int/double distinction.
- **The CLI has deterministic errors and parsing (#1207).** Errors go to stderr with exit 2 for usage failures and 1 for runtime failures, top-level `-v` no longer hijacks subcommands, record-aware field parsing handles nested delimiters, and the version checker uses `pub_semver` with a zorphy User-Agent.
- **The MCP server validates protocol input and workspace paths (#1202).** JSON-RPC errors, notifications, malformed UTF-8, and broken stdout follow explicit contracts; filesystem tools reject lexical and symlink escapes. Bare catches across CLI/MCP code were replaced with typed handlers (#1189).
- **Annotation sites are strict-inference clean (#1211).** `ZorphyField` and `ZorphyIndex` declare explicit `Object?` bounds, avoiding fallback to `dynamic` without changing their accepted type set.

### Changed

- **The mutation stack moved to the shared Zuraffa packages (#1216).** Development dependencies now use `zuraffa_mutation_test` 2.0.0 and `zuraffa_mutation_gate` 0.18.0. The exclusion queue, ratchet, and tree guard live in the shared gate (#1184, #1192), and the swept-file ledger records newly graded sources (#1179, #1181, #1185, #1195).
- **The analyzer, lint, and release baseline was restored (#1174, #1208, #1220).** Internal modules were decomposed, the three packages share the A+ lint baseline, analyzer infos are clean, and API goldens match the merged public surface.
- **Local full-suite automation can finish (#1219).** The local CI per-step ceiling is 90 minutes. Root tooling, mutation tests, weights, and base-green repairs are included (#1176, #1178, #1180, #1191, #1193, #1203, #1212, #1221).

## [3.9.6] - 2026-12-17

### Added

- **A `@ZorphyValue` spec's named constructors are mirrored onto the generated
  class (#1169).** The generated value class no longer keeps only the default
  constructor: every named constructor the spec declares is re-emitted with its
  field wiring, so a value type can be built the way its source says it is.

### Fixed

- **`@ZorphyValue` nodes emit an identity-free descriptor (#1167).** A
  `@ZorphyValue` got no descriptor at all: `_emittable` required the entity
  archetype, so a descriptor-driven type registry silently lost the type. The
  shared half of the descriptor (typeName, fields, toWire, fromWire,
  fieldByPath) moves to `ZorphyTypeDescriptor`, `ZorphyEntityDescriptor` keeps
  its identity/patch surface on top of it, and `ZorphyValueDescriptor` is the
  identity-free family seam. Every non-generic node of a plain value hierarchy
  now carries its own descriptor registry field.

## [3.9.5] - 2026-12-16

### Fixed

- **A promoted field's `copyWith` carrier no longer casts to `Object`
  (#1160).** After the `== null` check promotes the parameter to non-null its
  static type is already `Object`, so `x as Object` cannot narrow and
  `dart analyze --fatal-infos` reports it as `unnecessary_cast` on the
  generated part. A new `promotedCast` helper skips exactly that
  un-narrowing cast (every other target keeps its cast, unlike the
  unpromoted `narrowingCast` sites), and both the value-class and the intent
  `copyWith` carriers go through it.

## [3.9.4] - 2026-12-16

### Change
- skip the no-op Object? field cast so --fatal-infos stays clean

## [3.9.3] - 2026-12-15

### Fixed

- **A wire type reached only through a barrel export is in the emitted closure
  (#1142).** The shared-part builder walked `libraryImports` when it collected a
  package's same-phase libraries, so a type declared in a sibling library and
  reached only through an `export 'src/...'` barrel was missing from the
  closure. In a real build its generated part is a same-phase output the builder
  cannot read, so the field type resolved to `InvalidType` and the emitted codec
  wrote the live object onto the wire while decoding it back through the
  boundary scalar path — a silent asymmetry between `toWire` and `fromWire`.
  The closure now follows `libraryExports` alongside `libraryImports`, so the
  declaring library is an IR node and the classifier emits the nested
  `toWire`/`fromWire` pair.

## [3.9.2] - 2026-12-15

### Added

- **JSON-safe wire forms for the scalar kinds and a generic intent `toWire`
  (#1120, #1121, #1131).** A generic intent's `toWire` carries its payload
  through `encode<T>` again (#1115, restored in #1139), and the scalar kinds
  whose Dart value is not JSON-native encode to a JSON-safe wire value instead
  of being emitted as-is.
- **The intent value surface and aligned collection snapshots (#1117, #1137,
  #1138).** An intent now declares the value half of its surface — `copyWith`
  and equality over its payload — and the emitted collection snapshots line up
  with it, so a copied intent and a wire round-trip describe the same value.

### Fixed

- **The release gate accepts the release it is running (#1104).** The internal
  `zorphy_annotation` pin has two legitimate shapes — `^<current version>` once
  the release is on the registry, and `^<previously published version>` in the
  commit that names a version the registry does not have yet — and
  `check_version_sync.sh` now accepts both, reading "previously published" from
  the same `annotation-v*` tags the internal-constraint guard reads. Before
  this, 3.9.0 was only publishable by hand-editing the pin. The widening is one
  release wide: a pin two releases stale is still rejected.
- **The runtime emitter snapshot is green again (#1136, #1140).** The aggregate
  snapshot matched `class <Name>Intent` with `indexOf`, which also matched
  `abstract interface class <Name>IntentCopyWith` and ran the block through
  every later carrier. `mutation_test` runs a manifest's command ladder once on
  unmodified code first, so that red snapshot aborted every sweep.
- **Two unscoped sources are registered (#1136, #1140).**
  `lib/src/cli/services/version_checker_hooks.dart` and
  `lib/src/plugin/plugin_context_from_node.dart` are in the scope with their
  measured weights, so the scope inventory is whole again.

### Changed

- **The naming utilities moved to `lib/src/utils/naming_utils.dart` (#1116).**
  `lib/src/cli/utils/naming_utils.dart` is removed. A direct importer uses the
  new path; `lib/src/cli/utils/index.dart` still re-exports it, so the barrel
  path keeps working.
- **v3 documentation (#1135).** The READMEs and the v3.2–v3.9 guides describe
  the current surface, and the site content is resynced.
- **CI and tooling (#1118, #1120, #1132, #1133, #1134).** The kill-set guard
  runs in CI, the emitter smoke runs against `zuraffa_core` on the aligned
  version, and the 1:1 source/test pairing gate is mechanical.

## [3.9.1] - 2026-12-14

### Fixed

- **A scaffold with a wire name no longer emits `@JsonKey` (#1107).** 3.9.0
  stopped re-exporting `json_annotation`, so `zorphy create` with a
  `name:!Type` field wrote a getter annotated `@JsonKey(name: ...)` that would
  not analyze unless the consumer added a dependency the scaffold never
  declared. The generated getter now carries zorphy's own
  `@ZorphyField(wireName: ...)`. `@JsonKey(name: ...)` is still *read* on input
  by analyzer URI, so existing sources keep working; only the emitted form
  changed.
- **The migrator resolves a `@JsonKey` it preserves (#1107).** A migrated
  library keeps `@JsonKey(...)` verbatim and turns `@Default(expr)` into
  `@JsonKey(defaultValue: expr)`, which the zorphy import no longer supplies.
  `Rewriter.ensureJsonAnnotationImport` now adds
  `import 'package:json_annotation/json_annotation.dart';` after the last
  existing import when the source keeps a `@JsonKey` and does not already
  import it. A `part of` file shares its library's imports and gets no
  directive.

## [3.9.0] - 2026-12-14

### Removed

- **The smart-merge module (#1027).** `lib/src/merge/` (`MergeOrchestrator`,
  `MergeStrategy`, `MergeResult`, `MergeMode`, the region parser, declaration
  scanner and AST diff) is gone, and so is its export from `lib/zorphy.dart`.
  The v3 shared-part builder replaces it:
  `ZorphySharedPartBuilder` in `lib/src/shared_part_builder.dart` writes the
  colocated `<library>.zorphy.dart` part directly. This is a breaking change to
  the surface #355 published; it ships in this minor by the maintainer's 3.9.0
  ruling (#1027) instead of a `^4.0.0` bump, to avoid a 45-repo solver cascade.
- **The legacy v2 annotation residue (#1027)** that `zorphy_annotation`
  deprecated with a removal version: `List_E` (use a plain `List`), `Opt` /
  `OptExtension` (use nullable values), the legacy `Patch<T>` entry point with
  `Patch.fromJson` (use `ZorphyPatch<T>`), and `ZorphyScalarKeyAccess` (use
  `principalKeyFields`, `encodeKey` or `keyDigest`).
- **The `json_annotation` re-export (#1027).** `zorphy_annotation` no longer
  depends on or re-exports `package:json_annotation`. The generator still
  recognizes `@JsonKey(name: ...)` by analyzer URI, but a consumer that keeps
  `@JsonKey` metadata (or generates an enum with wire names) must now declare
  `json_annotation` in its own `pubspec.yaml` and import
  `package:json_annotation/json_annotation.dart` itself. Scaffolded fields with
  a wire name and the migrator's output use `@ZorphyField(wireName: ...)`
  instead, and the migrator adds the `json_annotation` import when a kept
  `@JsonKey` needs it.

## [3.8.5] - 2026-12-13

### Fixed

- **A hierarchy intent leaf validates its own discriminator** (#1095):
  `_leafFromWireBody` now compares `rawMap[discriminatorKey]` with the node's own
  `discriminatorValue` and records a `FieldViolation` at `/<key>`, so a payload
  relabelled with a *sibling's* tag is a violation instead of a silent `ok`.
- **A standalone intent validates its discriminator too** (#1096, review follow-up):
  the guard no longer requires `superTypes.isNotEmpty`, because
  `IntentEmitter.toWire` stamps the tag on every intent, standalone included.
  `toWire` always writes it, so an intent's own wire still round-trips.
- **The dispatch descriptor declares the tag only when it is read** (#1093): a plain
  dispatch node emitted `final Object? tag = raw['kind'];` that nothing read, so
  `dart analyze --fatal-infos` failed the generated part on
  `unused_local_variable`. The body now collects the generic leaves first and
  declares the local only when it is read.


## [3.8.4] - 2026-12-13

### Fixed

- **The mock fixture seeder seeds a union root declared in another library**
  (#1086 / #1084): `_mockContracts` now reads the whole resolved node graph
  instead of only the roots of the composed hierarchy, so a required union
  root imported from a sibling library gets its `<Union>MockData` seed
  instead of `null`. Generic subtrees stay pruned, exactly as the codec
  prunes them.

## [3.8.3] - 2026-12-13

### Fixed

- **The mock fixture seeder honours `@ZorphyMock` before a field default, and
  seeds a required union root** (#1073 / #1074): an annotated field is seeded
  from its hint even when it declares a default, a required union root gets
  `<Union>MockData` instead of `null`, and the annotation is wired through the
  parser so the emitter sees it on the generated getter.

## [3.8.2] - 2026-12-13

### Added

- **`migrate_v3` bridges legacy field wire metadata to `@ZorphyField`
  (#1069).** `@JsonKey(name: …)` on a member of a Zorphy archetype is
  rewritten to `@ZorphyField(wireName: …)`, `ignore:` is carried over, and a
  `@JsonKey` option the first-party annotation does not have is dropped with a
  `// TODO(zorphy-migrate):` comment naming it. A Zorphy file that still
  carries `@JsonKey` on a non-Zorphy declaration gains the explicit
  `package:json_annotation` import, so the 3.9.0 removal of
  `zorphy_annotation`'s re-export cannot break it (#1027).
- **Generic dispatch codecs, an entity-only descriptor, and a generic entity
  diagnostic** (#1072): a `@ZorphyEntity` part can be described and decoded
  without naming its concrete type, and the diagnostic names the archetype that
  is missing a required capability.
- **`@ZorphyField` wire metadata and enum-collection mock seeds** (#1061), so a
  field's wire name / default is generated, and a mock for a
  `List<Enum>`/`Map<K, Enum>` field seeds real variants instead of empty values.
- **A downstream compatibility gate and a base-interface signature guard**
  (#1062 / #1065): the emitter's public API is pinned, and the emitted class's
  `implements` clause keeps the interfaces it declares.

### Fixed

- **A non-`$` declared interface survives on the generated class** (#1067), and
  the declared-interface dedupe is seeded with the emitter-added interfaces
  (#1070), so `implements Foo, ZorphyEntityBase<..>` is neither dropped nor
  duplicated.
- **The intent digest is opt-in and 3.7.0 wire dispatch is kept** (#1063): a part
  that carries a wire codec declares `ZorphyBoundedWireEncodable` beside its
  family marker, which is where `toWire` now lives.
- **The three over-slice sources are partitioned under the ideal mutation slice**
  (#1066), and two expectations that the opt-in wire capability moved are pinned
  again (2c06e248).

## [3.8.1] - 2026-12-13

### Fixed

- **The migration hierarchy walk is bounded.** `V3Codemod`'s entity-hierarchy
  classification guarded its worklist with `if (seen.add(next)) { ... }`, a
  shape whose inversion — exactly one of the mutants the sweep generates —
  re-pushed every visited neighbour forever, so `pending` and `component` grew
  until the host ran out of memory. The walk now guards on the already-seen
  side (`if (!seen.add(next)) continue;`), whose inversion skips every
  neighbour and terminates, and an explicit bound throws `StateError` naming
  the graph size instead of consuming the machine (#1058). A cyclic hierarchy
  terminates, pinned by a regression test with a 5 s timeout.

