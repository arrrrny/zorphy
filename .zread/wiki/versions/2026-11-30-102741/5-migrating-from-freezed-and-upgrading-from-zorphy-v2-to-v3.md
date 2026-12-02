This page is your practical migration hub for two common moves: converting Freezed models into Zorphy v3 archetypes, and upgrading an existing Zorphy v2 codebase to the v3 zero-preset model. You will use two different codemods, verify their dry-run output, and then finish with a small set of manual cleanup steps that keep generated code and build inputs aligned.

## Choose the Correct Migration Path
Start by identifying your source syntax. If your project uses `@freezed`, `@Freezed`, or `@unfreezed`, use `zorphy_migrator`. If your project already uses Zorphy v2 annotations such as `@Zorphy`, `@Zorphy2`, or `@ZorphySealed`, use `migrate_v3` from the `zorphy` package. These tools solve different problems and should not be treated as interchangeable.

```mermaid
flowchart TD
    A[Start migration] --> B{Source syntax?}
    B -->|Freezed annotations| C[zorphy_migrator]
    B -->|Zorphy v2 annotations| D[zorphy:migrate_v3]
    C --> E[Review dry-run diff and report]
    D --> F[Review planned rewrites and stale part cleanup]
    E --> G[Apply migration]
    F --> G
    G --> H[Delete stale generated files]
    H --> I[Run build_runner build]
    I --> J[Run dart analyze and fix remaining items]
```

The Freezed path is implemented as a separate package with resolved AST detection and span-based rewriting, so it preserves unrelated source while replacing only detected class spans. The v2 path is implemented inside the main `zorphy` package and focuses on annotation conversion, codec migration, and stale part cleanup.

Sources: [zorphy_migrator/README.md](zorphy_migrator/README.md#L1-L24), [zorphy/bin/migrate_v3.dart](zorphy/bin/migrate_v3.dart#L1-L13), [zorphy_migrator/lib/src/rewriter.dart](zorphy_migrator/lib/src/rewriter.dart#L1-L18), [zorphy/lib/src/migration/v3_codemod.dart](zorphy/lib/src/migration/v3_codemod.dart#L1-L37)

## Migrate from Freezed to Zorphy v3
Begin with a dry run so you can inspect the unified diff before changing source files. The Freezed migrator defaults to dry-run behavior, writes a Markdown report when requested, and can fail CI when manual work is detected. A successful run has exit code `0`; manual items produce `1`; analysis failures produce `2`.

| Command | What happens | When to use |
| --- | --- | --- |
| `zorphy_migrator migrate lib/ --dry-run` | Prints a unified diff and writes no files | First pass and review |
| `zorphy_migrator migrate lib/ --apply --report MIGRATION.md` | Rewrites source and writes a migration report | Applying after review |
| `zorphy_migrator migrate lib/ --apply --fail-on-manual` | Applies safe rewrites and exits `1` if manual work remains | CI enforcement |

Sources: [website/src/content/docs/guides/migrating-from-freezed.md](website/src/content/docs/guides/migrating-from-freezed.md#L12-L24), [zorphy_migrator/lib/src/cli.dart](zorphy_migrator/lib/src/cli.dart#L13-L44), [zorphy_migrator/lib/src/cli.dart](zorphy_migrator/lib/src/cli.dart#L152-L173)

The converter emits v3 archetypes directly. A migrated class with a `String id` becomes `@ZorphyEntity(principalKey: #id)`, while an id-less class becomes `@ZorphyValue()`. Freezed union variants become a `@ZorphyUnion()` root plus concrete `@ZorphyValue()` variants, and field references to other migrated classes are rewritten into the `$`-prefixed form expected by Zorphy code generation.

| Freezed input pattern | Zorphy v3 output pattern |
| --- | --- |
| `@freezed class User with _$User { const factory User({required String id, ...}) = _User; }` | `@ZorphyEntity(principalKey: #id) abstract class $User { ... }` |
| Freezed class without `String id` | `@ZorphyValue() abstract class $Foo { ... }` |
| `factory Result.ok(T value) = Ok;` | `@ZorphyUnion()` root plus `$Ok` variant |
| `@Default(0)` field metadata | `@JsonKey(defaultValue: 0)` on the generated getter |
| Field type referencing another migrated class | `$`-prefixed type reference |

Sources: [zorphy_migrator/lib/src/mapping.dart](zorphy_migrator/lib/src/mapping.dart#L8-L25), [zorphy_migrator/lib/src/model.dart](zorphy_migrator/lib/src/model.dart#L146-L157), [zorphy_migrator/lib/src/mapping.dart](zorphy_migrator/lib/src/mapping.dart#L111-L130), [zorphy_migrator/lib/src/mapping.dart](zorphy_migrator/lib/src/mapping.dart#L142-L164)

Some constructs are intentionally not auto-converted because they require human design decisions. These include mutable `@unfreezed` classes, custom getters or methods, non-factory constructors and asserts, and self-referential `@Default` expressions. The tool reports these with file and line information instead of silently dropping them.

Sources: [website/src/content/docs/guides/migrating-from-freezed.md](website/src/content/docs/guides/migrating-from-freezed.md#L36-L44), [zorphy_migrator/lib/src/freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L75-L101), [zorphy_migrator/lib/src/freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L142-L153), [zorphy_migrator/lib/src/freezed_detector.dart](zorphy_migrator/lib/src/freezed_detector.dart#L213-L224)

## Upgrade from Zorphy v2 to v3
Upgrade both packages together, resolve dependencies, and then run the bundled v3 codemod. The `migrate_v3` executable ships with Zorphy 3.x, not with 2.x. It is dry-run by default; add `--apply` only after you have reviewed the planned changes.

```bash
dart pub get
dart run zorphy:migrate_v3 lib/          # preview
dart run zorphy:migrate_v3 lib/ --apply  # rewrite in place
```

Sources: [MIGRATION_V3.md](MIGRATION_V3.md#L1-L12), [MIGRATION_V3.md](MIGRATION_V3.md#L70-L83), [zorphy/bin/migrate_v3.dart](zorphy/bin/migrate_v3.dart#L17-L49)

The v3 codemod removes legacy presets and `generate*` toggles, maps v2 root annotations to v3 archetypes, and migrates codec calls from JSON naming to wire naming. It also removes stale v2 part directives and can delete stale `.zorphy.dart` files when `--apply` is used.

| v2 surface | v3 replacement |
| --- | --- |
| `@Zorphy(...)` on a class with `id` | `@ZorphyEntity(principalKey: #id)` |
| `@Zorphy(...)` on an id-less class | `@ZorphyValue()` |
| `@ZorphySealed(...)` | `@ZorphyUnion()` |
| `toJson()` / `fromJson()` | `toWire()` / `fromWire()` (returns `ZorphyBoundaryResult<T>` — call `.getOrThrow()` or handle the boundary error explicitly for value-consuming calls) |
| Hand-written `part '*.zorphy.dart';` | Shared part inserted by `build_runner` |
| `copyWith` / `copyWithField` workflow | Patch workflow with `diff` and `apply` |

Sources: [MIGRATION_V3.md](MIGRATION_V3.md#L14-L28), [MIGRATION_V3.md](MIGRATION_V3.md#L35-L68), [zorphy/lib/src/migration/v3_codemod.dart](zorphy/lib/src/migration/v3_codemod.dart#L3-L35)

After applying v3 migration, regenerate with `dart run build_runner build`. In the v3 layout, do not rely on `--delete-conflicting-outputs`; that flag was removed in newer `build_runner` releases. Then run static analysis and resolve any remaining application-level incompatibilities.

Sources: [MIGRATION_V3.md](MIGRATION_V3.md#L77-L86), [zorphy/lib/src/migration/migrate_v3_runner.dart](zorphy/lib/src/migration/migrate_v3_runner.dart#L96-L109)

## Post-Migration Cleanup and Validation
Treat migration as a two-phase operation: automated rewrite first, repository cleanup second. In both migration paths, delete obsolete generated files from the previous system, remove old dependencies, and regenerate from the new source of truth. This prevents stale symbols and duplicate part inputs from masking real compile errors.

**Freezed blocked classes:** If a class has a manual item, the migrator leaves that class unchanged. Removing `freezed_annotation` and all `*.freezed.dart` files at this point breaks that class. Migrate every blocked class first, or retain their dependencies and generated files until they are migrated.

| Step | Freezed migration | v2 to v3 upgrade |
| --- | --- | --- |
| Remove old dependencies | Remove `freezed` and `freezed_annotation` | Ensure `zorphy` and `zorphy_annotation` are both on v3 |
| Remove stale generated files | Delete `*.freezed.dart` and stale `*.g.dart` where applicable | Delete stale `*.zorphy.dart` files |
| Part directives | Drop `.freezed.dart` parts; let v3 builder insert shared part | Remove hand-written zorphy part lines |
| Regenerate | `dart run build_runner build` | `dart run build_runner build` |
| Validate | `dart analyze` | `dart analyze` |

Sources: [website/src/content/docs/guides/migrating-from-freezed.md](website/src/content/docs/guides/migrating-from-freezed.md#L46-L58), [zorphy_migrator/lib/src/report.dart](zorphy_migrator/lib/src/report.dart#L49-L71), [MIGRATION_V3.md](MIGRATION_V3.md#L77-L86)

Use this troubleshooting table when migration output is not what you expected.

| Symptom | Likely cause | Action |
| --- | --- | --- |
| Freezed tool exits `1` with manual items | Unsupported constructs were detected | Open the report and migrate those items manually |
| Freezed tool exits `2` | Analysis or argument error | Verify `dart pub get` succeeded and command syntax is correct |
| v3 tool reports no Dart files | Wrong target path | Run against `lib/` or the intended package directory |
| Build still sees old symbols | Stale generated files remain | Delete old generated outputs and rebuild |
| Union code no longer compiles after Freezed migration | `when` / `map` calls remain | Replace with Dart 3 exhaustive `switch` expressions |

Sources: [zorphy_migrator/lib/src/cli.dart](zorphy_migrator/lib/src/cli.dart#L31-L80), [zorphy/lib/src/migration/migrate_v3_runner.dart](zorphy/lib/src/migration/migrate_v3_runner.dart#L26-L35), [zorphy_migrator/lib/src/report.dart](zorphy_migrator/lib/src/report.dart#L61-L71)

## Continue Your Zorphy Path
After migration, choose the next page based on your immediate goal. If you are still choosing model shapes, review archetype selection first. If you need command-level details for project setup and diagnostics, continue with CLI and MCP tooling. For deeper architectural context, move into the build pipeline and generated-surface pages.

- [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent)
- [Scaffolding with the Zorphy CLI and AI Agent MCP Server](4-scaffolding-with-the-zorphy-cli-and-ai-agent-mcp-server)
- [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts)
- [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults)
- [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult)
- [The Freezed-to-Zorphy Migration Engine and Span Rewriter](23-the-freezed-to-zorphy-migration-engine-and-span-rewriter)
- [The V2-to-V3 AST Codemod and Part Directive Cleanup](24-the-v2-to-v3-ast-codemod-and-part-directive-cleanup)