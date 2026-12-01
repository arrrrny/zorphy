The `zorphy_cli` executable is the developer-facing front door to the toolkit: a thin `args`-based command runner that delegates every meaningful action to a testable service layer. This page dissects three concerns that live behind that front door — the **command surface** registered on the runner, the **template generation pipeline** that turns a handful of `--field` flags into a compiling v3 source file, and the **project diagnostics** (`validate`, `doctor`, `self-update`) that keep a codebase healthy after generation. It deliberately stops at the CLI boundary; the MCP server that mirrors these commands, the plugin system, and the AST merge engine are covered on their own pages.

## The Command Surface

Every invocation enters through a single `CommandRunner<void>` in the binary entry point. The runner registers eleven subcommands and short-circuits on `-v`/`--version` before dispatch, so version reporting never touches the filesystem or network. Each subcommand is a private `Command<void>` subclass whose `run()` method parses `argResults`, constructs a config object, and hands off to a service — the command classes themselves contain no generation or diagnostic logic.

| Command | Purpose | Delegates to | Exit on error |
|---------|---------|--------------|---------------|
| `create` | Scaffold an entity/value/union/state/intent with fields & variants | `EntityCreator.create` | yes |
| `new` | Quick-create a minimal entity | `EntityCreator.create` | yes |
| `enum` | Generate an enum with optional `member:wire` pairs | `EntityCreator.createEnum` | yes |
| `add-field` | Insert fields into an existing entity file | `EntityCreator.addFields` | yes |
| `list` | Enumerate v3 archetype declarations under a directory | (inline AST scan) | no |
| `build` / `watch` | Wrap `dart run build_runner` | subprocess | propagates code |
| `from-json` | Infer an entity tree from a JSON sample | `EntityCreator.create` | yes |
| `validate` | Static project health scan | `ProjectValidator` | yes (on errors) |
| `self-update` | Check pub.dev & `dart pub global activate` | `VersionChecker` | yes |
| `doctor` | Delete stale parts & regenerate cleanly | `DoctorService` | yes |

The `create` command is the richest: it accepts `--archetype` (constrained to the five `ZorphyArchetype` names), `--principal-key`, `--replay-safe`, repeatable `--field`, repeatable `--variant` (`Variant:field:type`), `--filter`, `--extends`, `--subtypes`, `--generate-subs`, and `--dry-run`. Its private `_parseFields` helper splits a comma-separated field list while tracking `<`/`>` depth, so `Map<String,$Product>` survives as one token rather than being shredded at the inner comma. **However**, the top-level `args` list splits `--field` values at commas *before* `_parseFields` runs, so a generic type containing a comma (e.g., `Map<String,int>`) is still broken into fragments that fail field parsing. Use the `--field` option with non-comma generic types; for a comma-containing map type, edit the scaffold by hand after generation. (`from-json` is **not** a workaround here: for `{"values":{"a":1}}` it infers a nested entity reference rather than `Map<String,int>`, and it does not create that nested entity.)

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L20-L100), [archetype.dart](zorphy/lib/src/archetype.dart#L1-L3)

The diagram below shows how a `create` invocation flows from argument parsing through the service layer to a written file, and where the `--dry-run` gate short-circuits disk writes.

```mermaid
flowchart TD
    A["zorphy create -n User --field ..."] --> B["_CreateCommand.run"]
    B --> C["parse --field / --variant"]
    C --> D["EntityConfig(...)"]
    D --> E["EntityCreator.create"]
    E --> F["FieldNormalizer.normalizeField"]
    F --> G["ImportResolver.resolveImports"]
    G --> H["EntityTemplateGenerator.generate"]
    H --> I{"dryRun?"}
    I -- yes --> J["return EntityResult (no write)"]
    I -- no --> K["write <snake>.dart (+ subtypes)"]
    K --> L["print Created entity + next steps"]
```

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L102-L144), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L70-L140)

## The Template Generation Pipeline

`EntityCreator` is the orchestrator; it is the only component that touches the filesystem during creation. Its `create` method runs a fixed sequence — validate the config, normalize every field, resolve imports, generate content, then (unless dry-run) create the directory and write the file. This ordering matters: normalization must precede import resolution because the resolver inspects the `$`-prefixed types that normalization produces, and generation must precede the write because the generator is a pure function of the config plus the resolved import list.

Sources: [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L26-L140)

### Config validation before emission

Before any work begins, `_validateConfig` enforces the archetype-specific invariants that would otherwise produce non-compiling output. An `intent` must carry an explicit `replaySafe` decision; an `entity` must have a valid Dart-identifier principal key; a `union` must declare at least one variant; and every variant's class name and factory name must be valid identifiers that do not collide with the union root. These are the CLI-side mirror of the compile-time diagnostic gates, catching mistakes at scaffold time rather than at build time.

Sources: [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L142-L175)

### Field normalization and the `$` / `$$` / `!` conventions

`FieldNormalizer` is where the terse CLI type syntax becomes real Dart. The three sigils carry semantic weight:

| Marker | Meaning | Normalization behavior |
|--------|---------|------------------------|
| `$Type` | Nested Zorphy entity (first-order) | prefixed/validated against on-disk declaration |
| `$$Type` | Polymorphic/sealed base (second-order) | preserved as shared-base reference |
| `!Type` | External type (SDK, plugin wrapper) | stripped of `!`, left untouched — no prefix, no import |
| `Type` / `Type?` | Primitive or enum | primitives pass through; enums detected on disk |

The most subtle logic lives in `_determinePrefix`, which decides whether a referenced type should be emitted as `$X`, `$$X`, or bare `X`. It reads the target file, **strips comments first** (so a doc comment mentioning `abstract class $X` cannot cause a false match), then looks for `abstract class $$X` (second-order), `abstract class $X` (first-order), or neither (a hand-written plain class, emitted bare). A missing file is treated as a forward reference and assumed to be a first-order entity, which lets a batch of interdependent scaffolds resolve once the sibling exists.

Sources: [field_normalizer.dart](zorphy/lib/src/cli/services/field_normalizer.dart#L15-L140), [naming_utils.dart](zorphy/lib/src/cli/utils/naming_utils.dart#L42-L83)

### Import resolution

`ImportResolver.resolveImports` walks the extracted type references and emits relative `import '../<snake>/<snake>.dart';` lines for sibling entities, adds a shared enum index import when a non-primitive, non-entity type is referenced, and wires up the `extends` interface and explicit subtypes. External (`!`) types are only imported when they turn out to be a sibling entity already on disk — otherwise the user is responsible for the import. This keeps generated files self-consistent without over-reaching into user-owned types.

Sources: [import_resolver.dart](zorphy/lib/src/cli/services/import_resolver.dart#L15-L88)

### Code-builder emission

`EntityTemplateGenerator` builds every declaration as a `package:code_builder` `Spec` and formats the assembled library exactly once with `DartFormatter` — there is no structural `StringBuffer` assembly. The generator emits a colocated part directive (`<snake>.g.dart`) rather than the retired v3 `_br_/` mirror tree, and the `part` URI is always just the file name, so it never embeds a directory walk or a quote-bearing path segment.

Sources: [entity_template_generator.dart](zorphy/lib/src/cli/generators/entity_template_generator.dart#L6-L124)

The archetype annotation is the zero-toggle v3 surface: an `entity` becomes `@ZorphyEntity(principalKey: #id)`, a `value` becomes `@ZorphyValue`, a `union` becomes `@ZorphyUnion`, a `state` becomes `@ZorphyState`, and an `intent` becomes `@ZorphyIntent(replaySafe: <bool>)`. A root entity also gets its identity field prepended automatically, because the v3 diagnostics reject a `principalKey` that names no field — identity is a promise the annotation makes, not an optional toggle.

Sources: [entity_template_generator.dart](zorphy/lib/src/cli/generators/entity_template_generator.dart#L154-L177), [entity_template_generator.dart](zorphy/lib/src/cli/generators/entity_template_generator.dart#L220-L259)

### JSON inference and enums

Two commands reuse the same `EntityCreator` pipeline with a different front end. `from-json` decodes a sample JSON file, infers field types (with `DateTime` detection for ISO strings), and singularizes list keys into nested entity names. It collects nested maps/lists into a local `nested` list, but that list is **never passed to `EntityCreator` nor printed** — the nested definitions are discarded, so a parent that references a nested type refers to a type that does not exist as a generated class. A trailing `?` in a JSON key marks the field nullable. `enum` normalizes each `--value` into a `(member, wire)` pair, supporting explicit `member:wire` syntax and auto-escaping Dart-reserved words with a trailing underscore.

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L496-L562), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L178-L254)

## Project Diagnostics: `validate`

The `validate` command runs `ProjectValidator`, a dependency-light static analyzer that scans source directories (default `lib`) for the four failure modes that most often break a Zorphy build. It deliberately uses line-based YAML scanning and analyzer AST parsing rather than pulling in a YAML dependency. The command supports `--json` for machine consumption and exits non-zero when any finding is an error.

```mermaid
flowchart LR
    A["validate"] --> B["_checkPubDependencies"]
    A --> C["scan source dirs"]
    C --> D{"@Zorphy annotation?"}
    D -- yes --> E["_checkPartDirectives"]
    D -- yes --> F["_checkGeneratedFiles"]
    B --> G["ValidationResult"]
    E --> G
    F --> G
    G --> H{"hasErrors?"}
    H -- yes --> I["exit 1"]
    H -- no --> J["exit 0"]
```

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L565-L655), [project_validator.dart](zorphy/lib/src/cli/services/project_validator.dart#L62-L105)

The four checks are: **pub dependencies** (that `zorphy` and `zorphy_annotation` are in `dependencies` and `build_runner` in `dev_dependencies`), **part directives** (that each annotated source declares both `<base>.zorphy.dart` and `<base>.g.dart` parts), **generated-file existence**, and **staleness** (a source whose modification time is newer than its generated counterpart is flagged as a warning). Annotation and part-directive detection parse the AST first and fall back to string search only if parsing throws, so a `@Zorphy` mentioned in a comment does not produce a false positive.

Sources: [project_validator.dart](zorphy/lib/src/cli/services/project_validator.dart#L33-L59), [project_validator.dart](zorphy/lib/src/cli/services/project_validator.dart#L111-L204), [project_validator.dart](zorphy/lib/src/cli/services/project_validator.dart#L258-L395)

## Project Diagnostics: `doctor`

Where `validate` only reports, `doctor` remediates. `DoctorService.run` executes a four-step workflow: find every `*.zorphy.dart` file, delete them (or list them under `--dry-run`), run `build_runner build --delete-conflicting-outputs`, then count regenerated files and scan them for lingering `InvalidType` tokens. The service is built for testability — file finding, deletion, process running, and reading are all injectable function typedefs — and it reports a `DoctorHealth` verdict: `healthy`, `warnings` (InvalidType remnants survived), or `unhealthy` (build_runner exited non-zero).

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L738-L806), [doctor_service.dart](zorphy/lib/src/cli/services/doctor_service.dart#L75-L140), [doctor_result.dart](zorphy/lib/src/cli/models/doctor_result.dart#L55-L64)

The relationship between the two diagnostics is complementary: `validate` is the read-only gate you run in CI, while `doctor` is the destructive repair you run locally when validation reports stale or missing generated files. Both accept `--dir`/`--source` and `--json`, giving them a uniform interface.

**v3 scaffold limitation:** A v3 scaffold generated by `create` or `from-json` has only a `.g.dart` part, but `validate` requires both `.g.dart` and `.zorphy.dart` parts and files. `doctor` only deletes `.zorphy.dart` files, so it cannot clear these findings. A CI gate following the validate/doctor workflow will fail on a valid v3 scaffold. Until the diagnostics are updated to match the generated scaffold, treat `validate` findings about missing `.zorphy.dart` files on v3 scaffolds as expected noise rather than actionable errors.

| Aspect | `validate` | `doctor` |
|--------|-----------|----------|
| Mutates disk | no | yes (deletes + regenerates) |
| Primary output | `ValidationResult` findings | `DoctorResult` health verdict |
| CI suitability | read-only gate | local repair |
| `--dry-run` | not applicable | lists files without deleting |
| Exit non-zero on | any error finding | unhealthy build |

Sources: [validation_result.dart](zorphy/lib/src/cli/models/validation_result.dart#L70-L98), [doctor_result.dart](zorphy/lib/src/cli/models/doctor_result.dart#L118-L130)

## Self-Update and Version Comparison

The `self-update` command is backed by `VersionChecker`, which queries the pub.dev package API, extracts the latest stable version (falling back to a versions-list scan that separates stable from prerelease), and compares it against the CLI's compiled `_version` constant. The comparison logic correctly ranks a stable release above a prerelease of the same numeric base — so a CLI installed as `3.0.0-dev.8` learns that stable `3.0.0` shipped — and compares two prereleases of the same base by their numeric identifiers. When an update is available and `--check` is absent, it runs `dart pub global activate zorphy` and verifies by re-reading `zorphy_cli --version`. All network and process failures are caught and surfaced as messages rather than stack traces.

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L657-L736), [version_checker.dart](zorphy/lib/src/cli/services/version_checker.dart#L52-L108), [version_checker.dart](zorphy/lib/src/cli/services/version_checker.dart#L283-L356)

## Where to Go Next

The CLI is one of two front doors onto the same service layer. To see how the **Model Context Protocol server** re-exposes these exact commands to AI agents over a serialized request protocol, continue to [Model Context Protocol Server Architecture and Request Serialization](20-model-context-protocol-server-architecture-and-request-serialization). For the compile-time diagnostic gates that the CLI's config validation anticipates, read [Mock Data Seeding and Compile-Time Diagnostic Gates](18-mock-data-seeding-and-compile-time-diagnostic-gates). To understand how the generated `.g.dart` part actually gets produced from the source abstract class, follow the build in [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts). And for extending what the generator emits, see [Extensible Emission via the Typed Plugin System](21-extensible-emission-via-the-typed-plugin-system).