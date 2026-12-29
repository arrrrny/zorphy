---
schema_version: 1
repo: arrrrny/zorphy
layout: multi-package
primary_package: zorphy@3.11.7
generated_from_commit: a00ca9da
existing_example_status: partial
packages:
  - name: zorphy
    path: zorphy
    kind: cli
    example_dir: zorphy/example
    entrypoint: zorphy/example/lib/main.dart
  - name: zorphy_annotation
    path: zorphy_annotation
    kind: dart
    example_dir: zorphy_annotation/example
    entrypoint: zorphy_annotation/example/bin/zorphy_annotation_example.dart
  - name: zorphy_migrator
    path: zorphy_migrator
    kind: cli
    example_dir: zorphy_migrator/example
    entrypoint: zorphy_migrator/example/bin/zorphy_migrator_example.dart
total_requirements: 18
---

# Example Plan — zorphy

## 1. Package Mission, Ecosystem Role & Repo Rules

- **Mission**: `zorphy` is a zero-preset Dart code generator built around five archetypes (`@ZorphyEntity`, `@ZorphyState`, `@ZorphyUnion`, `@ZorphyIntent`, `@ZorphyValue`). Declaring what a class *is* unconditionally generates immutable values, deep-copy `copyWith`, nested patches, boundary-safe wire codecs (`toWire`/`fromWire`), typed query field descriptors, reflection-free entity descriptors, CLI scaffolding, an MCP server, and migration codemods.
- **Ecosystem role**: Layer 0 foundational stack (`arrrrny/zorphy`) consumed by `zuraffa_core`, `zuraffa_codegen`, `zuraffa`, `zuraffa_flutter`, and every plugin/app in the Zuraffa v8 fleet. Monorepo root (`zorphy_monorepo`, private workspace) contains 3 version-locked publishable packages (`3.11.7`).
- **Package & barrel inventory**:
  - `zorphy@3.11.7` (path `zorphy/`, SDK `>=3.13.0 <4.0.0`):
    - Barrels (5): `builder.dart` (3), `json_to_entity.dart` (3), `validator.dart` (3), `zorphy.dart` (19 + re-exports `zorphy_annotation`), `zorphy_cli.dart` (29)
    - CLI executables (3): `zorphy` (`bin/zorphy_cli.dart`), `zorphy_mcp_server` (`bin/zorphy_mcp_server.dart`), `migrate_v3` (`bin/migrate_v3.dart`)
  - `zorphy_annotation@3.11.7` (path `zorphy_annotation/`, SDK `>=3.13.0 <4.0.0`, zero CLIs):
    - Barrels (2): `zorphy.dart` (93 + re-exports `meta`), `zorphy_annotation.dart` (122 + re-exports `meta`)
  - `zorphy_migrator@3.11.7` (path `zorphy_migrator/`, SDK `>=3.13.0 <4.0.0`):
    - Barrel (1): `zorphy_migrator.dart` (14)
    - CLI executable (1): `zorphy_migrator` (`bin/zorphy_migrator.dart`)
- **Mandatory repo rules** (from `AGENTS.md` and `~/.agents/AGENTS.md`):
  - **Zero-preset v3 archetypes**: never emit or document v2 `preset:` or `generate*` toggles; wire codecs generate unconditionally.
  - **No `json_annotation` re-export**: since #1027, `zorphy_annotation` depends only on `crypto` and `meta`; consumers using `@JsonKey` or wire-named enums declare `json_annotation` themselves.
  - **Zorphy CLI generation**: never hand-write `$<Name>` archetypes where CLI scaffolding applies, and never hand-edit `*.zorphy.dart` part files — regenerate with `zorphy build` / `dart run build_runner build`.
  - **CI alignment**: `zorphy/example/` also feeds `dart run snippets validate` for `README.md` fences.
  - **Spelling rule**: GitHub owner is `arrrrny` (exactly four `r`s).

## 2. Current Example Audit & Pub.dev Compliance Gap

| Check | Current State | Required Target | Gap? |
| ----- | ------------- | --------------- | ---- |
| `zorphy/example/` location | Present (`zorphy/example/`); 422 lines across 7 Dart files | Expand with self-verifying harness covering all 5 barrels + 3 CLIs | Yes |
| `zorphy/example/pubspec.yaml` | Present; `publish_to: "none"`; local `path:` deps to `../` and `../../zorphy_annotation` | Keep `publish_to: none` + local `path:` deps | No |
| `zorphy/example/README.md` | **Missing** | Full feature × surface × assertion table + CLI/build commands | Yes |
| `zorphy_annotation/example/` | **Missing** | Pub.dev-discoverable pure-Dart `example/` covering both barrels | Yes |
| `zorphy_migrator/example/` | **Missing** | Pub.dev-discoverable `example/` covering library API + CLI | Yes |
| Primary API coverage | `0 / 193` unique primary symbols counted by scanner (untagged by `main.dart` scan across workspace); `v3_archetypes` + `v3_union_runtime_test.dart` exercise runtime archetypes only | 100% of every barrel & CLI across all 3 publishable packages | Yes |

### Monorepo Sibling Matrix

| Package | Path | Publishable | `example_dir` | Entrypoint / Verification |
| ------- | ---- | ----------- | ------------- | ------------------------- |
| `zorphy` | `zorphy/` | Yes | `zorphy/example/` | `lib/main.dart` + `test/example_verification_test.dart` (REQ-08..REQ-17) |
| `zorphy_annotation` | `zorphy_annotation/` | Yes | `zorphy_annotation/example/` | `bin/zorphy_annotation_example.dart` (REQ-01..REQ-07) |
| `zorphy_migrator` | `zorphy_migrator/` | Yes | `zorphy_migrator/example/` | `bin/zorphy_migrator_example.dart` (REQ-18) |
| `zorphy_monorepo` | `.` | No (private workspace root) | n/a | Workspace container only |

### Audit of Existing `zorphy/example/`

- **Already present**: `lib/main.dart` (`$Task` entity wire round-trip), `lib/v3_archetypes/v3_archetypes.dart` (`$Notification`, `$OrderNotification`, composite-key `$CatalogItem`, `$Product`, 3-level `$Event`→`$SystemEvent`→`$DeployEvent`, `$UiState`, union `Loading`/`Ready`, etc.), `lib/crosslib/` (cross-library inheritance `base_shape.dart`, `intermediate.dart`, `circle.dart`, `use_circle.dart`), `test/v3_union_runtime_test.dart` (`when`/`maybeWhen`/sibling morphing).
- **Missing**: `zorphy/example/README.md`, `builder.dart`, `json_to_entity.dart`, `validator.dart`, `zorphy.dart` (plugin + migration API), `zorphy_cli.dart` (programmatic creators/validator/doctor/version checker), all 3 CLI subprocess suites (`zorphy`, `zorphy_mcp_server`, `migrate_v3`), plus the entire `zorphy_annotation/example/` and `zorphy_migrator/example/` packages.

## 3. Execution & Verification Harness

```bash
# 1. zorphy_annotation (REQ-01..REQ-07)
cd zorphy_annotation/example
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart run

# 2. zorphy (REQ-08..REQ-17)
cd ../../zorphy/example
dart pub get
dart run build_runner build --delete-conflicting-outputs
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test

# 3. zorphy_migrator (REQ-18)
cd ../../zorphy_migrator/example
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart run
```

- **Exit-code & output contract**: Each example prints `[PASS] REQ-XX: <title>` for every requirement it runs, `[WORKAROUND arrrrny/zorphy#N]` or `[BLOCKED arrrrny/zorphy#N]` if an issue was filed, and ends with `ALL CHECKS PASSED` (exit 0). Any unexpected assertion failure exits non-zero.
- **Offline determinism strategy**: All CLI subprocess invocations (`zorphy`, `zorphy_mcp_server`, `migrate_v3`, `zorphy_migrator`) execute via `Process.run` in an isolated `Directory.systemTemp.createTempSync('zorphy_example_')` cleaned up in `finally`. `VersionChecker` uses a fake `FetchJsonFunction` (zero network). `zorphy_mcp_server` is exercised over stdin/stdout JSON-RPC with deterministic inputs.

## 4. Exhaustive Requirements Matrix

| ID | Package / Barrel | Feature Area | Public Surface | Core Assertions | Status |
| -- | ---------------- | ------------ | -------------- | --------------- | ------ |
| REQ-01 | `zorphy_annotation` / `zorphy.dart` | Archetypes, Annotations & Bases | `ZorphyEntity`, `ZorphyState`, `ZorphyUnion`, `ZorphyIntent`, `ZorphyValue`, `ZorphyDomainBool`, `ZorphyRedacted`, `ZorphyMock`, `ZorphyMockPresets`, `ZorphyField`, `ZorphyIndex`, `*Base`, `ZorphyIntentDigest*` | All const annotations construct; SHA-256 intent digest is deterministic | PASS |
| REQ-02 | `zorphy_annotation` / `zorphy.dart` | Wire Contracts & Boundary Results | `ZorphyWireEncodable`, `ZorphyBoundedWireEncodable`, `ZorphyPolymorphicWire`, `zorphyWireMaxDepth`, `ZorphyWireCodecEntry`, `ZorphyWireCodecTable`, `ZorphyWireMode`, `ZorphyBoundaryResult`, `BoundaryOk`, `BoundaryErr`, `FieldViolation` | Bounded depth, codec table lookup, exhaustive boundary result & violations | PASS |
| REQ-03 | `zorphy_annotation` / `zorphy.dart` | Patch Algebra, List/Map Ops & Lenses | `ZorphyPatch`, `Patch*`, `ListPatchOp`, `List*`, `MapPatchOp`, `Map*`, `ListPatchDelta`, `MapPatchDelta`, `ZorphyPatchAlgebra`, `zorphyConflictPath`, `ZorphyPatchWire`, `PatchWire*`, `ZorphyPatchWireDecodable`, `ZorphyDescriptorPatchWire`, `ZorphyLens`, `PatchBase` | Compose/invert/conflict detection, list/map deltas, wire patch round-trip, lens get/set | PASS |
| REQ-04 | `zorphy_annotation` / `zorphy.dart` | Reflection-Free Descriptors & Key Digests | `ZorphyTypeDescriptor`, `ZorphyEntityDescriptor`, `ZorphySingleKeyDescriptor`, `ZorphyCompositeKeyDescriptor`, `ZorphyValueDescriptor`, `ZorphyIntentDescriptor`, `*Key*Digestible`, `*KeyDescriptorDigest` | Single & composite key digests, descriptor metadata without reflection | PASS |
| REQ-05 | `zorphy_annotation` / `zorphy.dart` | Deep Collection Equality & Hashing | `ListEquality`, `MapEquality`, `ZorphyCollections`, `zorphyCollectionEquals`, `zorphyCollectionHash` | Nested list/map equality matches hash codes; order sensitivity | PASS |
| REQ-06 | `zorphy_annotation` / `zorphy.dart` | Query Filters, Sorts & Iterable Ops | `Field`, `Filter`, `AlwaysMatch`, `Eq`, `Neq`, `Gt`, `Gte`, `Lt`, `Lte`, `Contains`, `InList`, `And`, `Or`, `Nested`, `Not`, `Has`, `FieldOps`, `CollectionFieldOps`, `StringFieldOps`, `NullableStringFieldOps`, `FilterOps`, `Sort`, `FieldSortOps`, `ZorphyQueryIterableExt` | Filter algebra evaluation, nested/boolean ops, multi-key sorting | PASS |
| REQ-07 | `zorphy_annotation` / `zorphy_annotation.dart` | Extended Filter/Sort Descriptors & `meta` | `ZorphyComparableFieldX`, `ZorphyNullableComparableFieldX`, `ZorphyBoolFieldX`, `ZorphyStringFieldX`, `ZorphyFieldListX`, `ZorphyFilter`, `ZorphyEquals`, `ZorphyNotEquals`, `ZorphyIn`, `ZorphyIsNull`, `ZorphyIsNotNull`, `ZorphyLessThan*`, `ZorphyGreaterThan*`, `ZorphyContains`, `ZorphyStartsWith`, `ZorphyAnd`, `ZorphyOr`, `ZorphyNot`, `ZorphyNested`, `ZorphySort`, `ZorphyKeySort` | Every `ZorphyFilter` & `ZorphySort` AST node constructs and matches; `meta` re-export | PASS |
| REQ-08 | `zorphy` / generated `v3_archetypes` | Generated Archetypes & Cross-Library | `Task`, `Notification`, `OrderNotification`, `CatalogItem`, `Product`, `Event`/`SystemEvent`/`DeployEvent`, `UiState`, `Loading`/`Ready`, `crosslib/` | Wire round-trip, composite `validateKey`, null-clearing `copyWith`, `when`/`maybeWhen`/morphing | WORKAROUND(#1383) |
| REQ-09 | `zorphy` / `builder.dart` | Builder Factories | `zorphyBuilder`, `ZorphyContractTestBuilder`, `zorphyContractTestBuilder` | Builders instantiate with valid `BuilderOptions` and declare expected extensions | PASS |
| REQ-10 | `zorphy` / `json_to_entity.dart` | JSON-to-Entity Inference | `JsonToEntity`, `JsonEntityResult`, `Field` | Infer nested objects, lists, nullable fields, and generated Dart source | PASS |
| REQ-11 | `zorphy` / `validator.dart` | AST Archetype Validator | `ZorphyDiagnosticSeverity`, `ZorphyDiagnostic`, `ZorphyArchetypeValidator` | Clean fixture passes; invalid `$`-spec reports typed error diagnostic | PASS |
| REQ-12 | `zorphy` / `zorphy.dart` | Plugin API & Archetype/Naming Utils | `PluginField`, `PluginContext`, `ZorphyPlugin`, `PluginRegistry`, `ZorphyArchetype`, `NamingUtils` | Register/execute custom plugin, naming conversions, all 5 archetype values | PASS |
| REQ-13 | `zorphy` / `zorphy.dart` | V2→V3 Codemod Library API | `V3Codemod`, `ArchetypeFacts`, `SubtypeDiagnostic` | Dry-run codemod rewrites `@Zorphy` / `.fromJson` to v3 archetypes | PASS |
| REQ-14 | `zorphy` / `zorphy_cli.dart` | CLI Models & Entity Creator API | `SubtypeResult`, `EntityCreator`, `ZorphyKind`, `UnionVariantDefinition`, `IndexDefinition`, `EntityConfig`, `FieldDefinition`, `EntityResult`, `EnumConfig`, `EnumResult`, `packageVersion` | Programmatic entity/union/enum generation in temp dir; version matches `3.11.7` | PASS |
| REQ-15 | `zorphy` / `zorphy_cli.dart` | CLI Validation, Doctor & Version Checker | `UpdateCheckResult`, `UpdateResult`, `ValidationSeverity`, `ValidationFinding`, `ValidationResult`, `DoctorHealth`, `DoctorResult`, `ProjectValidator`, `FetchJsonFunction`, `RunProcessFunction`, `VersionChecker`, `FindGeneratedFilesFunction`, `DeleteFileFunction`, `DoctorProcessRunner`, `ReadFileFunction`, `DoctorService` | Offline fake fetch/process/file seams verify healthy vs stale findings | PASS |
| REQ-16 | `zorphy` / CLI `zorphy` | `zorphy` CLI Subprocess Suite | `bin/zorphy_cli.dart`: `create`, `new`, `enum`, `add-field`, `from-json`, `build`, `list`, `validate`, `doctor`, `self-update --help` | Temp-project lifecycle exits 0, produces valid files, catches invalid input; from-json nested fixture exercises the `#1385` fix | PASS — #1385 fix landed, nested exercised |
| REQ-17 | `zorphy` / CLIs `zorphy_mcp_server` & `migrate_v3` | MCP Server & V3 Migration CLIs | `bin/zorphy_mcp_server.dart` (10 tools), `bin/migrate_v3.dart` (`--version`, dry-run, `--apply`) | JSON-RPC stdio lists all 10 tools & calls `list_entities`; `migrate_v3` rewrites fixture | PASS |
| REQ-18 | `zorphy_migrator` / `zorphy_migrator.dart` + CLI | Freezed & Exchangeable Migrator | `MigratorCli`, `ExchangeableDetector`, `FreezedDetector`, `ZorphyRenderer`, `FreezedField`, `UnionVariant`, `ManualItem`, `ModelDialect`, `FreezedClassModel`, `MigrationReport`, `ConvertedClass`, `Rewriter`, `SpanReplacement`, `replacementsFor`, CLI `zorphy_migrator` | Detects both dialects, renders v3 archetypes, CLI `--dry-run`/`--apply`/`--report`/`--fail-on-manual` | PASS |

### REQ-01: `zorphy_annotation` — Archetypes, Field Annotations, Base Contracts & Intent Digest

- **Package & Barrel(s)**: `zorphy_annotation` — `package:zorphy_annotation/zorphy.dart`, `package:zorphy_annotation/zorphy_annotation.dart`
- **Target Example File(s)**: `zorphy_annotation/example/bin/zorphy_annotation_example.dart`
- **Public Surface Covered**: `ZorphyEntity`, `ZorphyState`, `ZorphyUnion`, `ZorphyIntent`, `ZorphyValue`, `ZorphyDomainBool`, `ZorphyRedacted`, `ZorphyMock`, `ZorphyMockPresets`, `ZorphyField`, `ZorphyIndex`, `ZorphyEntityBase`, `ZorphyStateBase`, `ZorphyUnionBase`, `ZorphyIntentBase`, `ZorphyIntentDigestible`, `ZorphyValueBase`, `ZorphyPolymorphicBase`, `ZorphyIntentDigestCall`, `ZorphyIntentDigest`
- **Scenario to Implement**: Instantiate all five archetype annotations (`principalKey` single & composite on `ZorphyEntity`, `replaySafe` on `ZorphyIntent`), field/mock/redaction annotations (`ZorphyDomainBool`, `ZorphyRedacted`, `ZorphyMock`, `ZorphyMockPresets`, `ZorphyField`, `ZorphyIndex`), implement minimal base contract fixtures, and compute SHA-256 digests with `ZorphyIntentDigest` / `ZorphyIntentDigestCall`.
- **Assertions Required**:
  - Same intent name + canonical payload yields identical digest across key orderings.
  - Different payloads or intent names yield distinct digests.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `ZorphyIntentDigest` failing to canonicalize nested map key order before SHA-256 hashing.

### REQ-02: `zorphy_annotation` — Wire Contracts, Depth Guards & Boundary Results

- **Package & Barrel(s)**: `zorphy_annotation` — `package:zorphy_annotation/zorphy.dart`, `package:zorphy_annotation/zorphy_annotation.dart`
- **Target Example File(s)**: `zorphy_annotation/example/bin/zorphy_annotation_example.dart`
- **Public Surface Covered**: `ZorphyWireEncodable`, `ZorphyBoundedWireEncodable`, `ZorphyPolymorphicWire`, `zorphyWireMaxDepth`, `ZorphyWireCodecEntry`, `ZorphyWireCodecTable`, `ZorphyWireMode`, `ZorphyBoundaryResult`, `BoundaryOk`, `BoundaryErr`, `FieldViolation`
- **Scenario to Implement**: Implement a codec fixture covering `ZorphyWireEncodable`, `ZorphyBoundedWireEncodable`, `ZorphyPolymorphicWire`, inspect `zorphyWireMaxDepth`, register entries in `ZorphyWireCodecTable` using `ZorphyWireCodecEntry` and every `ZorphyWireMode`, and exhaustively switch over `ZorphyBoundaryResult` (`BoundaryOk` / `BoundaryErr`) carrying `FieldViolation` entries.
- **Assertions Required**:
  - Exceeding `zorphyWireMaxDepth` yields `BoundaryErr` instead of stack overflow.
  - `ZorphyWireCodecTable` resolves registered type tags and rejects unknown tags.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `BoundaryErr` formatting dropping nested `FieldViolation.path` segments.

### REQ-03: `zorphy_annotation` — Patch Algebra, List/Map Delta Ops, Wire Patches & Lenses

- **Package & Barrel(s)**: `zorphy_annotation` — `package:zorphy_annotation/zorphy.dart`, `package:zorphy_annotation/zorphy_annotation.dart`
- **Target Example File(s)**: `zorphy_annotation/example/bin/zorphy_annotation_example.dart`
- **Public Surface Covered**: `ZorphyPatch`, `PatchValue`, `PatchUnchanged`, `PatchSet`, `PatchDelta`, `PatchNested`, `ListPatchOp`, `ListReplaceAll`, `ListAppend`, `ListRemoveAt`, `ListUpdateAt`, `ListUpsert`, `ListRemove`, `MapPatchOp`, `MapReplaceAll`, `MapPut`, `MapRemove`, `ListPatchDelta`, `MapPatchDelta`, `ZorphyPatchAlgebra`, `zorphyConflictPath`, `ZorphyPatchWire`, `PatchWireSet`, `PatchWireReplacement`, `ZorphyPatchWireDecodable`, `ZorphyDescriptorPatchWire`, `ZorphyLens`, `PatchBase`
- **Scenario to Implement**: Construct every `PatchValue` variant (`PatchUnchanged`, `PatchSet`, `PatchDelta`, `PatchNested`), every `ListPatchOp` (`ListReplaceAll`, `ListAppend`, `ListRemoveAt`, `ListUpdateAt`, `ListUpsert`, `ListRemove`) inside `ListPatchDelta`, every `MapPatchOp` (`MapReplaceAll`, `MapPut`, `MapRemove`) inside `MapPatchDelta`, exercise `ZorphyPatchAlgebra`, `zorphyConflictPath`, `ZorphyPatchWire` (`PatchWireSet`, `PatchWireReplacement`), `ZorphyPatchWireDecodable`, `ZorphyDescriptorPatchWire`, `ZorphyLens`, and `PatchBase`.
- **Assertions Required**:
  - List and map deltas apply cleanly, compose associatively, and detect conflicting paths via `zorphyConflictPath`.
  - `ZorphyLens` satisfies get-set / set-get / set-set laws.
  - `ZorphyPatchWire` variants distinguish explicit `null` clear from unchanged.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `ListRemoveAt` out-of-bounds throwing `RangeError` instead of a typed violation.

### REQ-04: `zorphy_annotation` — Reflection-Free Descriptors & Key Digests

- **Package & Barrel(s)**: `zorphy_annotation` — `package:zorphy_annotation/zorphy.dart`, `package:zorphy_annotation/zorphy_annotation.dart`
- **Target Example File(s)**: `zorphy_annotation/example/bin/zorphy_annotation_example.dart`
- **Public Surface Covered**: `ZorphyTypeDescriptor`, `ZorphyEntityDescriptor`, `ZorphySingleKeyDescriptor`, `ZorphyCompositeKeyDescriptor`, `ZorphyValueDescriptor`, `ZorphyIntentDescriptor`, `ZorphyKeyMapDigestible`, `ZorphySingleKeyDigestible`, `ZorphyCompositeKeyDigestible`, `ZorphySingleKeyDescriptorDigest`, `ZorphyCompositeKeyDescriptorDigest`
- **Scenario to Implement**: Exercise both `ZorphySingleKeyDescriptor` and `ZorphyCompositeKeyDescriptor` (with `ZorphyEntityDescriptor`, `ZorphyValueDescriptor`, `ZorphyIntentDescriptor`, and `ZorphyTypeDescriptor`), and compute key digests via `ZorphyKeyMapDigestible`, `ZorphySingleKeyDigestible`, `ZorphyCompositeKeyDigestible`, `ZorphySingleKeyDescriptorDigest`, and `ZorphyCompositeKeyDescriptorDigest`.
- **Assertions Required**:
  - Composite key digest is order-sensitive (`('a', 'b') != ('b', 'a')`) and collision-free (`('a:b', 'c') != ('a', 'b:c')`).
- **Battle-Test Probes (Likely Real Gaps)**:
  - Null component inside composite key crashing digest generation instead of validating.

### REQ-05: `zorphy_annotation` — Deep Collection Equality & Hashing

- **Package & Barrel(s)**: `zorphy_annotation` — `package:zorphy_annotation/zorphy.dart`, `package:zorphy_annotation/zorphy_annotation.dart`
- **Target Example File(s)**: `zorphy_annotation/example/bin/zorphy_annotation_example.dart`
- **Public Surface Covered**: `ListEquality`, `MapEquality`, `ZorphyCollections`, `zorphyCollectionEquals`, `zorphyCollectionHash`
- **Scenario to Implement**: Compare nested lists, maps, and mixed structures through `ListEquality`, `MapEquality`, `ZorphyCollections`, `zorphyCollectionEquals`, and `zorphyCollectionHash`.
- **Assertions Required**:
  - Equal nested collections produce identical `zorphyCollectionHash` values even when map keys were inserted in different orders.
  - Distinct list ordering yields inequality and non-matching lists return `false`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Cyclic or deeply nested maps causing stack overflow or hash divergence from `==`.

### REQ-06: `zorphy_annotation` — Query Filters, Sorts & Iterable Extensions

- **Package & Barrel(s)**: `zorphy_annotation` — `package:zorphy_annotation/zorphy.dart`, `package:zorphy_annotation/zorphy_annotation.dart`
- **Target Example File(s)**: `zorphy_annotation/example/bin/zorphy_annotation_example.dart`
- **Public Surface Covered**: `Field`, `Filter`, `AlwaysMatch`, `Eq`, `Neq`, `Gt`, `Gte`, `Lt`, `Lte`, `Contains`, `InList`, `And`, `Or`, `Nested`, `Not`, `Has`, `FieldOps`, `CollectionFieldOps`, `StringFieldOps`, `NullableStringFieldOps`, `FilterOps`, `Sort`, `FieldSortOps`, `ZorphyQueryIterableExt`
- **Scenario to Implement**: Build typed `Field` accessors over an in-memory catalog list and evaluate every `Filter` node (`AlwaysMatch`, `Eq`, `Neq`, `Gt`, `Gte`, `Lt`, `Lte`, `Contains`, `InList`, `And`, `Or`, `Nested`, `Not`, `Has`), fluent operators (`FieldOps`, `CollectionFieldOps`, `StringFieldOps`, `NullableStringFieldOps`, `FilterOps`), `Sort`/`FieldSortOps`, and `ZorphyQueryIterableExt`.
- **Assertions Required**:
  - Every filter variant produces exact expected matching subsets.
  - Multi-key ascending/descending sorts break ties deterministically.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `NullableStringFieldOps` throwing on `null` receivers during substring matching.

### REQ-07: `zorphy_annotation` — Extended `ZorphyFilter` / `ZorphySort` AST & `meta` Re-export

- **Package & Barrel(s)**: `zorphy_annotation` — `package:zorphy_annotation/zorphy_annotation.dart`
- **Target Example File(s)**: `zorphy_annotation/example/bin/zorphy_annotation_example.dart`
- **Public Surface Covered**: `ZorphyComparableFieldX`, `ZorphyNullableComparableFieldX`, `ZorphyBoolFieldX`, `ZorphyStringFieldX`, `ZorphyFieldListX`, `ZorphyFilter`, `ZorphyEquals`, `ZorphyNotEquals`, `ZorphyIn`, `ZorphyIsNull`, `ZorphyIsNotNull`, `ZorphyLessThan`, `ZorphyLessThanOrEqual`, `ZorphyGreaterThan`, `ZorphyGreaterThanOrEqual`, `ZorphyContains`, `ZorphyStartsWith`, `ZorphyAnd`, `ZorphyOr`, `ZorphyNot`, `ZorphyNested`, `ZorphySort`, `ZorphyKeySort` (+ re-exported `package:meta/meta.dart` `@immutable`)
- **Scenario to Implement**: Construct and exhaustively switch over every `ZorphyFilter` subtype using the 5 `*FieldX` extensions and build `ZorphySort` / `ZorphyKeySort` specifications; confirm `@immutable` resolves directly from `package:zorphy_annotation/zorphy_annotation.dart`.
- **Assertions Required**:
  - Every `ZorphyFilter` subtype constructs with exact field name and operand values and supports exhaustive switching.
  - `ZorphyKeySort` handles ascending/descending ordering flags.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Symbol exported in `zorphy_annotation.dart` missing from `zorphy.dart` unexpectedly when migrating consumers.

### REQ-08: `zorphy` — Generated v3 Archetypes & Cross-Library Inheritance

- **Package & Barrel(s)**: `zorphy` — generated `zorphy/example/lib/v3_archetypes/v3_archetypes.dart` & `crosslib/`
- **Target Example File(s)**: `zorphy/example/lib/main.dart`, `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: Existing generated `Task`, `Notification`, `OrderNotification`, `CatalogItem` (composite key), `Product`, `Event`/`SystemEvent`/`DeployEvent`, `UiState`, union `Loading`/`Ready`, and cross-library `Circle`
- **Scenario to Implement**: Run wire round-trips, null-clearing `copyWith`, `Patch.diff`/`apply`/`compose`/`invert`, composite `validateKey` (both valid and partial-null violation), union `when`/`maybeWhen`/morphing, and cross-library inheritance assertions.
- **Assertions Required**:
  - `CatalogItem` reports `FieldViolation` on nullable `sku == null` and passes when populated.
  - Union morphing preserves references and dispatches exhaustively.
  - Wire round-trip preserves exact equality across all archetypes.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Nullable field `copyWith(field: null)` failing to clear instead of keeping previous value.

### REQ-09: `zorphy` — `builder.dart` Production & Contract-Test Builders

- **Package & Barrel(s)**: `zorphy` — `package:zorphy/builder.dart`
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `zorphyBuilder`, `ZorphyContractTestBuilder`, `zorphyContractTestBuilder`
- **Scenario to Implement**: Instantiate `zorphyBuilder(BuilderOptions.empty)`, `ZorphyContractTestBuilder()`, and `zorphyContractTestBuilder(BuilderOptions.empty)` and inspect their `buildExtensions`.
- **Assertions Required**:
  - Production builder declares `.zorphy.dart` output extension; contract-test builder declares its test extension.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `buildExtensions` drifting from `build.yaml` configuration.

### REQ-10: `zorphy` — `json_to_entity.dart` Inference API

- **Package & Barrel(s)**: `zorphy` — `package:zorphy/json_to_entity.dart`
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `JsonToEntity`, `JsonEntityResult`, `Field`
- **Scenario to Implement**: Pass a representative JSON sample (primitives, nullable, nested object, typed list) into `JsonToEntity`, inspect the resulting `JsonEntityResult` and `Field` definitions, and assert valid v3 `@ZorphyEntity` / `@ZorphyValue` output with zero v2 `preset:` syntax.
- **Assertions Required**:
  - Emitted source contains `$` spec class, `part '...zorphy.dart';`, and typed getters matching every inferred `Field`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Empty JSON list or heterogeneous numeric types (`[1, 2.5]`) causing malformed field type emission.

### REQ-11: `zorphy` — `validator.dart` AST Archetype Validator

- **Package & Barrel(s)**: `zorphy` — `package:zorphy/validator.dart`
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `ZorphyDiagnosticSeverity`, `ZorphyDiagnostic`, `ZorphyArchetypeValidator`
- **Scenario to Implement**: Run `ZorphyArchetypeValidator` over both a valid `@ZorphyEntity` file and an intentionally malformed fixture in a temp dir, inspecting `ZorphyDiagnostic` entries and `ZorphyDiagnosticSeverity`.
- **Assertions Required**:
  - Valid fixture produces zero error diagnostics.
  - Malformed fixture produces at least one typed diagnostic with accurate severity and location.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Validator throwing raw analyzer exception on a syntax-error input file.

### REQ-12: `zorphy` — `zorphy.dart` Plugin System & Archetype/Naming Utilities

- **Package & Barrel(s)**: `zorphy` — `package:zorphy/zorphy.dart`
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `PluginField`, `PluginContext`, `ZorphyPlugin`, `PluginRegistry`, `ZorphyArchetype`, `NamingUtils`
- **Scenario to Implement**: Implement a custom `ZorphyPlugin`, register it in `PluginRegistry`, invoke it with a `PluginContext` and `PluginField` list, iterate all `ZorphyArchetype` enum values, and verify `NamingUtils` conversions (snake/camel/pascal/strip `$`).
- **Assertions Required**:
  - Registered plugin is discovered and invoked with expected `PluginContext`.
  - `NamingUtils` converts edge names cleanly (acronyms, `$`-prefixed names).
- **Battle-Test Probes (Likely Real Gaps)**:
  - Duplicate plugin registration silently overwriting instead of signaling error.

### REQ-13: `zorphy` — `zorphy.dart` V2-to-V3 Migration Library API

- **Package & Barrel(s)**: `zorphy` — `package:zorphy/zorphy.dart`
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `V3Codemod`, `ArchetypeFacts`, `SubtypeDiagnostic`
- **Scenario to Implement**: Pass a synthetic v2 `@Zorphy()` / `@ZorphySealed()` Dart source fixture through `V3Codemod`, inspect `ArchetypeFacts` and `SubtypeDiagnostic`, and assert the transformed output adopts v3 zero-preset archetypes and `fromWire`/`toWire`.
- **Assertions Required**:
  - V2 annotations rewrite to `@ZorphyEntity`/`@ZorphyValue`/`@ZorphyUnion` without `preset:`.
  - Subtype diagnostics report any unmigratable inheritance shape cleanly.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `V3Codemod` dropping `@JsonKey` annotations or breaking doc comments during rewrite.

### REQ-14: `zorphy` — `zorphy_cli.dart` Programmatic Entity/Enum Creator API

- **Package & Barrel(s)**: `zorphy` — `package:zorphy/zorphy_cli.dart`
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `SubtypeResult`, `EntityCreator`, `ZorphyKind`, `UnionVariantDefinition`, `IndexDefinition`, `EntityConfig`, `FieldDefinition`, `EntityResult`, `EnumConfig`, `EnumResult`, `packageVersion`
- **Scenario to Implement**: Using `EntityCreator` inside a temp directory, programmatically create an entity (`EntityConfig`, `FieldDefinition`, `IndexDefinition`, `ZorphyKind`), a union (`UnionVariantDefinition`), a subtype (`SubtypeResult`), and an enum (`EnumConfig`, `EnumResult`), asserting `EntityResult` and `packageVersion`.
- **Assertions Required**:
  - Created files contain valid v3 declarations and `part '<name>.zorphy.dart';`.
  - `packageVersion` equals `3.11.7`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `EntityCreator` emitting stale `part 'x.g.dart'` instead of `part 'x.zorphy.dart'`.

### REQ-15: `zorphy` — `zorphy_cli.dart` Validation, Doctor & Update Checker Services

- **Package & Barrel(s)**: `zorphy` — `package:zorphy/zorphy_cli.dart`
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `UpdateCheckResult`, `UpdateResult`, `ValidationSeverity`, `ValidationFinding`, `ValidationResult`, `DoctorHealth`, `DoctorResult`, `ProjectValidator`, `FetchJsonFunction`, `RunProcessFunction`, `VersionChecker`, `FindGeneratedFilesFunction`, `DeleteFileFunction`, `DoctorProcessRunner`, `ReadFileFunction`, `DoctorService`
- **Scenario to Implement**: Exercise `ProjectValidator` against a temp project (`ValidationResult`, `ValidationFinding`, `ValidationSeverity`), run `DoctorService` with fake `FindGeneratedFilesFunction`/`DeleteFileFunction`/`DoctorProcessRunner`/`ReadFileFunction` (`DoctorResult`, `DoctorHealth`), and run `VersionChecker` with fake `FetchJsonFunction`/`RunProcessFunction` (`UpdateCheckResult`, `UpdateResult`) completely offline.
- **Assertions Required**:
  - Clean project reports healthy `DoctorHealth` and zero error `ValidationFinding` items.
  - Newer mocked version triggers `UpdateCheckResult` indicating update available without spawning network calls.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `VersionChecker` mis-comparing prerelease versions (`3.11.6` vs `3.11.6-dev.1`).

### REQ-16: `zorphy` — `zorphy` CLI Executable Subprocess Lifecycle

- **Package & Barrel(s)**: `zorphy` — CLI `bin/zorphy_cli.dart` (`zorphy`)
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `zorphy` executable subcommands: `create`, `new`, `enum`, `add-field`, `from-json`, `build`, `list`, `validate`, `doctor`, `self-update --help`, `--help`
- **Scenario to Implement**: Invoke `dart run ../bin/zorphy_cli.dart` in an isolated temp Dart project exercising `create`, `new`, `enum`, `add-field`, `from-json` (temp JSON file), `list`, `validate`, `doctor`, `build --help` (and optional `build` on a minimal temp project), and `self-update --help`.
- **Assertions Required**:
  - Every command exits 0 on valid input and non-zero with clear stderr on missing/invalid args.
  - `list` discovers the entity created by `create` and the field added by `add-field`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `add-field` corrupting formatting or duplicating imports on repeated calls.
  - `from-json` emitting non-compiling code for nested arrays.

### REQ-17: `zorphy` — `zorphy_mcp_server` & `migrate_v3` CLI Subprocesses

- **Package & Barrel(s)**: `zorphy` — CLIs `bin/zorphy_mcp_server.dart` (`zorphy_mcp_server`), `bin/migrate_v3.dart` (`migrate_v3`)
- **Target Example File(s)**: `zorphy/example/test/example_verification_test.dart`
- **Public Surface Covered**: `zorphy_mcp_server` (JSON-RPC stdio tools: `create_entity`, `create_enum`, `add_field`, `list_entities`, `migrate_v3`, `new_entity`, `create_entity_from_json`, `build`, `validate`, `doctor`) and `migrate_v3` (`--version`, `--help`, dry-run, `--apply`)
- **Scenario to Implement**: Spawn `zorphy_mcp_server` over stdio, send `initialize`, `tools/list`, and a `tools/call` (`list_entities` against a temp project), then close stdin cleanly; invoke `migrate_v3 --version`, dry-run on a temp v2 fixture, and `--apply` on a copy verifying transformation.
- **Assertions Required**:
  - `tools/list` exposes all 10 tool names accurately.
  - `migrate_v3` dry-run does NOT mutate disk; `--apply` rewrites v2 annotations cleanly and exits 0.
- **Battle-Test Probes (Likely Real Gaps)**:
  - `zorphy_mcp_server` hanging instead of exiting cleanly when stdin closes.
  - `migrate_v3` missing `--version` or exiting 0 when invoked with zero args and no `--help`.

### REQ-18: `zorphy_migrator` — Library API & CLI Executable

- **Package & Barrel(s)**: `zorphy_migrator` — `package:zorphy_migrator/zorphy_migrator.dart`, CLI `bin/zorphy_migrator.dart` (`zorphy_migrator`)
- **Target Example File(s)**: `zorphy_migrator/example/bin/zorphy_migrator_example.dart`
- **Public Surface Covered**: `MigratorCli`, `ExchangeableDetector`, `FreezedDetector`, `ZorphyRenderer`, `FreezedField`, `UnionVariant`, `ManualItem`, `ModelDialect`, `FreezedClassModel`, `MigrationReport`, `ConvertedClass`, `Rewriter`, `SpanReplacement`, `replacementsFor`, CLI executable `zorphy_migrator`
- **Scenario to Implement**: Construct temp Dart fixtures for both `@freezed` (entity, value, union, `@Default`, `@JsonKey`) and `@ExchangeableObject` / `@ExchangeableEnum` dialects. Exercise `FreezedDetector`, `ExchangeableDetector`, `ZorphyRenderer`, `Rewriter`, `SpanReplacement`, `replacementsFor`, and `MigratorCli` programmatically, then spawn `dart run ../bin/zorphy_migrator.dart` with `--dry-run`, `--apply --report MIGRATION.md`, and `--fail-on-manual`.
- **Assertions Required**:
  - Both dialects (`ModelDialect`) convert to zero-preset v3 archetypes with `@JsonKey(defaultValue: ...)` preserved.
  - `--dry-run` leaves source untouched; `--report` emits a Markdown report matching `MigrationReport`; `--fail-on-manual` exits 1 when a `ManualItem` is emitted.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Overlapping `SpanReplacement` ranges throwing inside `Rewriter` instead of reporting conflict.

## 5. Public API Coverage Accounting

| Package | Barrel | Total Symbols | Primary Symbols | Zorphy Companions (Parents) | Covered by REQs | Unaccounted |
| ------- | ------ | ------------- | --------------- | --------------------------- | --------------- | ----------- |
| `zorphy` | `builder.dart` | 3 | 3 | 0 (0) | `REQ-09` | `0` |
| `zorphy` | `json_to_entity.dart` | 3 | 3 | 0 (0) | `REQ-10` | `0` |
| `zorphy` | `validator.dart` | 3 | 3 | 0 (0) | `REQ-11` | `0` |
| `zorphy` | `zorphy.dart` | 19 | 19 | 0 (0) | `REQ-12..REQ-13` | `0` |
| `zorphy` | `zorphy_cli.dart` | 29 | 29 | 0 (0) | `REQ-12, REQ-14..REQ-15` | `0` |
| `zorphy_annotation` | `zorphy.dart` | 93 | 93 | 0 (0) | `REQ-01..REQ-06` | `0` |
| `zorphy_annotation` | `zorphy_annotation.dart` | 122 | 122 | 0 (0) | `REQ-01..REQ-07` | `0` |
| `zorphy_migrator` | `zorphy_migrator.dart` | 14 | 14 | 0 (0) | `REQ-18` | `0` |

Note: `zorphy.dart` (19) and `zorphy_cli.dart` (29) share `ZorphyArchetype`, `NamingUtils`, and the 10 `entity_creator` symbols; `zorphy_annotation`'s `zorphy.dart` (93) is a strict subset of `zorphy_annotation.dart` (122). All 4 CLI executables (`zorphy`, `zorphy_mcp_server`, `migrate_v3`, `zorphy_migrator`) are covered as subprocesses in `REQ-16..REQ-18`.

## 6. Gap & Workaround Log

| Req ID | Owning Repo | Misfire Summary | Issue (`/oracle-create-issue`) | Workaround / Status |
| ------ | ----------- | --------------- | ------------------------------ | ------------------- |
| REQ-08 | `arrrrny/zorphy` | Cross-library `@ZorphyValue` inheritance (`base_shape.dart` → `intermediate.dart` → `circle.dart`) emits `final class` parents without unnamed constructors, causing 4 Dart 3 compile errors in `intermediate.zorphy.dart` and `circle.zorphy.dart` when `crosslib/use_circle.dart` is imported | https://github.com/arrrrny/zorphy/issues/1383 | `WORKAROUND(#1383)` — `.workarounds/crosslib-final-class-extends/workaround.md`; `crosslib/use_circle.dart` skipped loudly in `example_verification_test.dart` |
| REQ-16 | `arrrrny/zorphy` | CLI `from-json` populates `nested` map list without writing nested entity files (leaving dangling imports and undefined `$OrderAddress`/`$OrderItem`) and emits `dynamic?` for `null` JSON values | https://github.com/arrrrny/zorphy/issues/1385 | `FIXED(#1385)` — `FromJsonCommand` generates nested entity files and emits `Object?` (not `dynamic?`); `REQ-16` exercises a nested fixture and asserts the generated files; workaround retired (see `.workarounds/from-json-nested-entities/workaround.md`) |
