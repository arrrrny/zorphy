# zorphy Example

Self-verifying runnable example and test harness covering `REQ-08` through
`REQ-17` from [`EXAMPLE_PLAN.md`](../../EXAMPLE_PLAN.md) using local `path:`
dependencies (`../` and `../../zorphy_annotation`).

`lib/main.dart` and `lib/v3_archetypes/v3_archetypes.dart` also contain the
`#region` markers validated against `zorphy/README.md` by `dart run snippets validate`.

## Setup, Codegen & Verification

```bash
# from the repo root: resolve the parent package first so the example's
# parent-package entrypoints (../bin/zorphy_cli.dart, ../bin/migrate_v3.dart,
# ../bin/zorphy_mcp_server.dart) can resolve package:zorphy/ and package:args/
cd zorphy
dart pub get
cd example
dart pub get
dart run build_runner build
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test -r expanded
```

> Note: `build_runner` 2.17 removed `--delete-conflicting-outputs`; passing it
> emits a deprecation warning and is ignored.

To run the minimal standalone entrypoint after `build_runner build`:

```bash
dart run lib/main.dart
```

`REQ-16` and `REQ-17` compile `../bin/zorphy_cli.dart` and `../bin/migrate_v3.dart`
once into temporary `.dill` kernel snapshots inside `Directory.systemTemp` so
all subprocess invocations run offline and cleanly in isolation without repeated
cold JIT compilation of `package:analyzer`.

## Feature × Public Surface × Assertion Matrix

| ID | Feature Area | Public Surface Covered | Core Assertions | Status |
| -- | ------------ | ---------------------- | --------------- | ------ |
| REQ-08 | Generated v3 Archetypes & Cross-Library | `Task`, `Notification`, `OrderNotification`, `CatalogItem`, `Product`, `Event`/`SystemEvent`/`DeployEvent`, `UiState`, `Loading`/`Ready`, `crosslib/` | Wire round-trips, composite `validateKey`, null-clearing `copyWith`, `Patch` diff/apply/compose/invert, union `when`/`maybeWhen`/morphing (`crosslib/use_circle.dart` blocked on `#1383`) | WORKAROUND(#1383) |
| REQ-09 | Builder Factories | `zorphyBuilder`, `ZorphyContractTestBuilder`, `zorphyContractTestBuilder` | Expected `.zorphy.dart` and contract-test `buildExtensions`; rejects unknown options | PASS |
| REQ-10 | JSON-to-Entity Inference | `JsonToEntity`, `JsonEntityResult`, `Field` | Primitive, nullable, nested object, list, empty list, and mixed numeric list inference | PASS |
| REQ-11 | AST Archetype Validator | `ZorphyDiagnosticSeverity`, `ZorphyDiagnostic`, `ZorphyArchetypeValidator` | Valid fixture emits zero diagnostics; invalid intent reports all 4 typed error codes; syntax-error input does not crash | PASS |
| REQ-12 | Plugin API & Archetype/Naming Utils | `PluginField`, `PluginContext`, `ZorphyPlugin`, `PluginRegistry`, `ZorphyArchetype`, `NamingUtils` | Custom plugin transforms class/union/patch/descriptor and directives; all 5 archetypes; naming conversions (including per-uppercase `toSnakeCase` and exact `isContainerType`) | PASS |
| REQ-13 | V2→V3 Codemod Library API | `V3Codemod`, `ArchetypeFacts`, `SubtypeDiagnostic` | `archetypeFactsIn`, annotation & codec rewrite (`fromWire` + `.getOrThrow()`, `toWire`), no `preset:`, typed `SubtypeDiagnostic` | PASS |
| REQ-14 | CLI Models & Entity Creator API | `SubtypeResult`, `EntityCreator`, `ZorphyKind`, `UnionVariantDefinition`, `IndexDefinition`, `EntityConfig`, `FieldDefinition`, `EntityResult`, `EnumConfig`, `EnumResult`, `packageVersion` | Programmatic entity/union/subtype/enum generation emitting `.zorphy.dart` parts; `packageVersion == '3.11.8'` | PASS |
| REQ-15 | CLI Validation, Doctor & Version Checker | `UpdateCheckResult`, `UpdateResult`, `ValidationSeverity`, `ValidationFinding`, `ValidationResult`, `DoctorHealth`, `DoctorResult`, `ProjectValidator`, `VersionChecker`, `DoctorService` + callback typedefs | Clean project validates; offline fake seams exercise `DoctorService` and `VersionChecker` (including prerelease comparison) | PASS |
| REQ-16 | `zorphy` CLI Subprocess Suite | `bin/zorphy_cli.dart`: `create`, `new`, `enum`, `add-field`, `from-json`, `build --help`, `list`, `validate`, `doctor --dry-run`, `self-update --help`, `--help` | Temp-project lifecycle exits 0, `list` finds created entity, `add-field` appends getter, missing args exit non-zero with stderr (nested fixture; `#1385` fix landed) | PASS (nested; #1385 fixed) |
| REQ-17 | MCP Server & V3 Migration CLIs | `bin/zorphy_mcp_server.dart` (10 tools), `bin/migrate_v3.dart` (`--version`, `--help`, dry-run, `--apply`) | JSON-RPC stdio lists all 10 tools, `list_entities` resolves inside workspace root, EOF exits 0; `migrate_v3` dry-run leaves disk intact, `--apply` rewrites v2 fixture | PASS |

## Known Gaps & Workarounds

| Req ID | Issue | Summary | Workaround |
| ------ | ----- | ------- | ---------- |
| REQ-08 | [arrrrny/zorphy#1383](https://github.com/arrrrny/zorphy/issues/1383) | Cross-library `@ZorphyValue` inheritance (`base_shape.dart` → `intermediate.dart` → `circle.dart`) emits `final class` parents without unnamed constructors, causing 4 Dart 3 compile errors when `crosslib/use_circle.dart` is imported. | `WORKAROUND(crosslib-final-class-extends)` — `crosslib/use_circle.dart` import/assertion is skipped loudly with `[BLOCKED arrrrny/zorphy#1383]` in `test/example_verification_test.dart`; see `.workarounds/crosslib-final-class-extends/workaround.md`. |
| REQ-16 | [arrrrny/zorphy#1385](https://github.com/arrrrny/zorphy/issues/1385) | CLI `from-json` populates `nested` without generating nested entity files (leaving dangling imports and undefined `$OrderAddress`/`$OrderItem`) and emits `dynamic?` for `null` JSON values. | `FIXED(#1385)` — `FromJsonCommand` now generates nested entity files and maps null to `Object?`; `REQ-16` exercises a nested fixture and asserts the generated files and `Object?` (not `dynamic?`); the workaround is retired (see `.workarounds/from-json-nested-entities/workaround.md`). |
