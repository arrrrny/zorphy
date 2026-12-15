## [Unreleased]

### Changed

- **The naming utilities moved to `lib/src/utils/naming_utils.dart` (#1116).**
  `lib/src/cli/utils/naming_utils.dart` is removed. A direct importer uses the
  new path; `lib/src/cli/utils/index.dart` still re-exports it, so the barrel
  path keeps working.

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

