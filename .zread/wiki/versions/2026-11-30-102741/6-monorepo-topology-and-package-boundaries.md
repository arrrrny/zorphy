The Zorphy repository is structured as a **version-locked monorepo** comprising three distinct Dart packages—`zorphy_annotation`, `zorphy`, and `zorphy_migrator`—alongside supporting infrastructure and documentation. Understanding the architectural boundaries between these packages is essential for navigating the codebase, extending the code generation pipeline, and maintaining compatibility across both consumer applications and automated release gates. This page dissects the repository topology, the separation between public APIs and internal `lib/src` modules, inter-package dependency constraints, and the build-runner integration that connects Zorphy to downstream Dart projects.

Sources: [AGENTS.md](AGENTS.md#L24-L29), [zorphy/pubspec.yaml](zorphy/pubspec.yaml#L1-L10)

## Repository Topology and Dependency Flow

At the highest level of abstraction, the Zorphy monorepo enforces a strict **directed acyclic dependency graph** across its three published packages. `zorphy_annotation` sits at the foundation as a lightweight, mostly declarative and runtime-support package; `zorphy` sits at the center as both the build-time code generator and primary developer/agent CLI & MCP toolkit; and `zorphy_migrator` sits at the top as a standalone Freezed-to-Zorphy codemod tool that depends on `zorphy_annotation` for type definitions and rewriter logic. Before examining the specific responsibilities of each package, the diagram below illustrates how the three packages, their executables, and the local example application relate to one another.

```mermaid
graph TD
    subgraph Monorepo["Zorphy Monorepo (Version-Locked 3.0.0-dev.10)"]
        ZA["zorphy_annotation<br/>Runtime Annotations & Support Types"]
        Z["zorphy<br/>Generator, CLI & MCP Server"]
        ZM["zorphy_migrator<br/>Freezed-to-Zorphy Codemod"]
        EX["zorphy/example<br/>Consumer Integration Example"]
        SCRIPTS["scripts/<br/>CI & Release Gates"]
        WEB["website/<br/>Docusaurus Documentation"]
    end

    Z -->|"hosted: ^3.0.0-dev.10<br/>dev override: path ../zorphy_annotation"| ZA
    ZM -->|"hosted: ^3.0.0-dev.10"| ZA
    EX -->|"dev_dependency: path ../"| Z
    EX -->|"dependency: path ../../zorphy_annotation"| ZA

    Z -->|"executables"| Z_CLI["zorphy (zorphy_cli)<br/>zorphy_mcp_server<br/>migrate_v3"]
    ZM -->|"executable"| ZM_CLI["zorphy_migrator"]
    SCRIPTS -->|"validates & publishes"| ZA
    SCRIPTS -->|"validates & publishes"| Z
    SCRIPTS -->|"validates & publishes"| ZM
```

All three packages share an identical semantic version string (`3.0.0-dev.10`) and target the exact same Dart SDK constraint (`>=3.12.0 <4.0.0`), ensuring that prerelease milestones and final releases advance in strict lockstep across the entire ecosystem. Both `zorphy` and `zorphy_migrator` declare `zorphy_annotation: ^3.0.0-dev.10` as a hosted dependency in their `pubspec.yaml` manifests, while local development and the bundled example resolve `zorphy_annotation` via `pubspec_overrides.yaml` path directives. In addition to the three core packages, the repository hosts `zorphy/example` (an unpublished integration fixture with `publish_to: "none"`), `website` (a Docusaurus documentation site), and `scripts` (bash-based integrity and two-phase release automation).

Sources: [zorphy/pubspec.yaml](zorphy/pubspec.yaml#L1-L18), [zorphy_annotation/pubspec.yaml](zorphy_annotation/pubspec.yaml#L1-L22), [zorphy_migrator/pubspec.yaml](zorphy_migrator/pubspec.yaml#L1-L26), [AGENTS.md](AGENTS.md#L64-L75)

## Package Responsibilities and Boundary Comparisons

Each package in the monorepo is bounded by a specific compile-time and runtime responsibility. Mixing these responsibilities—such as importing heavy build-time analyzer libraries into lightweight annotation packages or runtime scaffolds—is prevented by architectural design and verified by automated CI scripts. The table below summarizes the core dimensions of each package boundary before we examine their internal module structures in detail.

| Package | Primary Role | Key Dependencies | Published Executables | Public Barrel Entry Point |
| :--- | :--- | :--- | :--- | :--- |
| **`zorphy_annotation`** | Runtime annotations, sealed interfaces, patch algebra, wire boundary results, lenses, and descriptors | `crypto`, `json_annotation`, `meta` | None | `package:zorphy_annotation/zorphy_annotation.dart` |
| **`zorphy`** | Build-time `build_runner` generator, CLI scaffolding, MCP server, v2→v3 codemod, smart-merge engine, and typed plugin API | `zorphy_annotation`, `analyzer`, `build`, `source_gen`, `code_builder`, `args` | `zorphy`, `zorphy_mcp_server`, `migrate_v3` | `package:zorphy/zorphy.dart` |
| **`zorphy_migrator`** | Standalone Freezed-to-Zorphy AST migration CLI and reporting engine | `zorphy_annotation`, `analyzer`, `args`, `code_builder`, `path`, `dart_style` | `zorphy_migrator` | `package:zorphy_migrator/zorphy_migrator.dart` |

Sources: [zorphy_annotation/pubspec.yaml](zorphy_annotation/pubspec.yaml#L1-L25), [zorphy/pubspec.yaml](zorphy/pubspec.yaml#L9-L44), [zorphy_migrator/pubspec.yaml](zorphy_migrator/pubspec.yaml#L9-L27)

### `zorphy_annotation`: The Zero-Dependency-Light Runtime Foundation

`zorphy_annotation` defines the v3 language surface that user code imports directly. Rather than exposing legacy preset toggles, it provides the **five zero-preset archetype annotations** (`@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`, `@ZorphyState`, `@ZorphyIntent`) alongside runtime support types for nested patches (`PatchBase`), trust-boundary decoding (`ZorphyBoundaryResult`), typed field selectors (`ZorphyField`, `Field`, `ZorphyFilter`, `ZorphySort`), reflection-free descriptors (`ZorphyEntityDescriptor`), and JSON Pointer lenses (`Lens`). To preserve single-import ergonomics for consumers migrating from v2 or Freezed, its primary barrel (`zorphy_annotation.dart`) re-exports `package:json_annotation/json_annotation.dart` (for `@JsonKey`) and `package:meta/meta.dart` (for `@protected` and `@immutable`).

Sources: [zorphy_annotation/lib/zorphy_annotation.dart](zorphy_annotation/lib/zorphy_annotation.dart#L1-L48), [zorphy_annotation/lib/zorphy.dart](zorphy_annotation/lib/zorphy.dart#L1-L35), [zorphy_annotation/lib/src/archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L1-L43)

### `zorphy`: The Code Generation Engine and Multi-Entry Tooling Package

The `zorphy` package serves three distinct architectural roles within a single distribution: a **`build_runner` extension** (`zorphy/lib/builder.dart`), a **developer & AI-agent CLI** (`zorphy/lib/zorphy_cli.dart` and `bin/zorphy_cli.dart`), and an **MCP server & migration runner** (`lib/src/mcp/zorphy_mcp_server.dart` and `bin/migrate_v3.dart`). Crucially, `zorphy` exposes multiple top-level library entry points under `lib/` so that lightweight commands do not unnecessarily load the `analyzer` and `source_gen` dependencies. Its main barrel (`package:zorphy/zorphy.dart`) exports the public smart-merge API (`src/merge/merge.dart`), wire-kind vocabulary (`src/emission/wire_kind.dart`), the entire `zorphy_annotation` library, CLI entity creation utilities, the v2→v3 AST codemod, and the typed plugin API (`ZorphyPlugin` and `PluginContext`). By contrast, `package:zorphy/zorphy_cli.dart` exports only the CLI models, validators, doctor service, and entity creator, explicitly avoiding heavy build-time imports.

Sources: [zorphy/lib/zorphy.dart](zorphy/lib/zorphy.dart#L1-L36), [zorphy/lib/zorphy_cli.dart](zorphy/lib/zorphy_cli.dart#L1-L14), [zorphy/lib/builder.dart](zorphy/lib/builder.dart#L1-L24)

### `zorphy_migrator`: The Standalone Freezed Codemod

`zorphy_migrator` is an independent executable package designed to analyze existing Dart codebases using `freezed_annotation` and rewrite them into Zorphy v3 archetypes. It depends on `analyzer`, `code_builder`, `dart_style`, and `zorphy_annotation`, and exposes a single CLI binary (`zorphy_migrator`) that supports dry-run diffing, in-place rewriting (`--apply`), Markdown reporting (`--report`), and strict manual-intervention exit codes (`--fail-on-manual`). Meanwhile, the **v2-to-v3 upgrade codemod** (`migrate_v3`) lives inside the `zorphy` package itself (`zorphy/lib/src/migration/v3_codemod.dart`), ensuring that existing Zorphy v2 users can upgrade using the package they already have installed without needing a separate binary.

Sources: [zorphy_migrator/lib/zorphy_migrator.dart](zorphy_migrator/lib/zorphy_migrator.dart#L1-L11), [zorphy_migrator/lib/src/cli.dart](zorphy_migrator/lib/src/cli.dart#L13-L45), [zorphy/lib/zorphy.dart](zorphy/lib/zorphy.dart#L28-L30), [AGENTS.md](AGENTS.md#L68-L70)

## Public Barrels vs. Internal `lib/src` Module Topology

In the Dart package ecosystem, files under `lib/src/` are technically private implementation details, while files directly under `lib/` form the public API surface. However, in large-scale Dart and Flutter fleets, downstream teams frequently import internal modules via `implementation_imports` (for example, importing `MergeOrchestrator` or `MergeMode` from `package:zorphy/src/merge/merge.dart`). Zorphy treats **deletions of internal `lib/src` modules as de-facto breaking changes** and enforces module stability via `scripts/check_lib_src_tree.sh`. Before inspecting how that script operates, the tree visualization below maps the internal module organization across all three packages.

```mermaid
graph LR
    subgraph ZorphyPkg["zorphy/lib"]
        ZBarrel["zorphy.dart<br/>(Generator, Merge, Plugin, v3 Codemod)"]
        ZCliBarrel["zorphy_cli.dart<br/>(Lightweight CLI & Doctor API)"]
        ZBuilder["builder.dart<br/>(build_runner Factory)"]
        ZSrc["src/"]
        ZSrc --> ZParser["parser/ & emission/<br/>(Analyzer & code_builder)"]
        ZSrc --> ZMerge["merge/<br/>(Smart Regeneration AST Diff)"]
        ZSrc --> ZCli["cli/ & mcp/<br/>(EntityCreator & MCP Server)"]
        ZSrc --> VMig["migration/<br/>(V2-to-V3 Codemod)"]
        ZSrc --> ZPlugin["plugin/<br/>(Typed Plugin Pipeline)"]
    end

    subgraph AnnoPkg["zorphy_annotation/lib"]
        ABarrel["zorphy_annotation.dart & zorphy.dart"]
        ASrc["src/"]
        ASrc --> AArch["archetypes.dart & intent.dart"]
        ASrc --> APatch["patch.dart & patch_base.dart"]
        ASrc --> AQuery["query/ & lens.dart"]
        ASrc --> ABoundary["boundary.dart & descriptor"]
    end

    subgraph MigrPkg["zorphy_migrator/lib"]
        MBarrel["zorphy_migrator.dart"]
        MSrc["src/"]
        MSrc --> MDet["freezed_detector.dart"]
        MSrc --> MRewrite["rewriter.dart & mapping.dart"]
    end
```

Within `zorphy/lib/src/`, the directory structure partitions concerns into **parsing and intermediate representation** (`parser/`), **code emission** (`emission/` and `emitters/`), **smart-merge orchestration** (`merge/`), **CLI and MCP services** (`cli/` and `mcp/`), **v2-to-v3 migration** (`migration/`), **static analysis guards** (`analysis/` and `lints/`), and **third-party plugin extension** (`plugin/`). Meanwhile, `zorphy_annotation/lib/src/` organizes runtime primitives by domain (`archetypes.dart`, `intent.dart`, `patch.dart`, `boundary.dart`, `lens.dart`, `zorphy_entity_descriptor.dart`, and `query/`), and `zorphy_migrator/lib/src/` separates Freezed detection (`freezed_detector.dart`), exchangeable type analysis (`exchangeable_detector.dart`), span rewriting (`rewriter.dart`), and CLI reporting (`cli.dart`, `report.dart`).

Sources: [zorphy/lib/zorphy.dart](zorphy/lib/zorphy.dart#L8-L36), [zorphy_annotation/lib/zorphy_annotation.dart](zorphy_annotation/lib/zorphy_annotation.dart#L29-L48), [scripts/check_lib_src_tree.sh](scripts/check_lib_src_tree.sh#L1-L41)

## Build Pipeline Registration and Consumer Boundaries

For downstream consumer packages, the boundary between compile-time generation and runtime execution is mediated by `zorphy/build.yaml` and `zorphy/lib/builder.dart`. Zorphy registers a custom `Builder` (`zorphy:zorphy` mapped to `zorphyBuilder` in `package:zorphy/builder.dart`) with `auto_apply: dependents` and `build_to: source`. Rather than using `build_runner`'s `adds_to_library` mechanism (which writes into a hidden `_br_/` mirror directory), `zorphySharedPartBuilder` emits a colocated `<library>.zorphy.dart` (or `<library>.g.dart` for v3 CLI scaffolds) directly alongside the input Dart file. To prevent output collisions, `zorphy/build.yaml` disables `source_gen|combining_builder` and configures the builder to run before `json_serializable:json_serializable`.

In a consumer package such as `zorphy/example`, this creates a clean separation of dependencies: `zorphy_annotation` is declared under `dependencies` (because generated `.zorphy.dart` parts and user code reference runtime types from `package:zorphy_annotation/...`), whereas `zorphy` is declared under `dev_dependencies` (because it only runs at build time via `build_runner`). Both local development and CI's pre-publish gate utilize `pubspec_overrides.yaml` to resolve `zorphy_annotation` from the local monorepo path (`../../zorphy_annotation` or `../zorphy_annotation`) rather than fetching an older prerelease from pub.dev.

Sources: [zorphy/build.yaml](zorphy/build.yaml#L1-L34), [zorphy/lib/src/shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L20-L43), [zorphy/example/pubspec.yaml](zorphy/example/pubspec.yaml#L1-L20), [zorphy/example/pubspec_overrides.yaml](zorphy/example/pubspec_overrides.yaml#L1-L4), [zorphy/pubspec_overrides.yaml](zorphy/pubspec_overrides.yaml#L1-L8)

## Version Lockstep and Two-Phase Release Enforcement

Maintaining three interdependent packages across prerelease milestones (`-dev.N`) requires strict synchronization of version numbers and internal version constraints. Zorphy enforces this through two complementary pre-publish scripts: `scripts/check_version_sync.sh` and `scripts/check_internal_constraints.sh`. `check_version_sync.sh` verifies that `zorphy`, `zorphy_annotation`, and `zorphy_migrator` declare the exact same `version:` string in their respective `pubspec.yaml` files, and that `zorphy` and `zorphy_migrator` constrain `zorphy_annotation` to either `path` (for local overrides) or `^<version>`.

Because a new prerelease version does not yet exist on pub.dev at the moment the release commit is created, `scripts/check_internal_constraints.sh` enforces a **two-phase release invariant** (issue #325): prior to publishing, the internal `zorphy_annotation` constraint in `zorphy` and `zorphy_migrator` must still match the numeric `major.minor.patch` base line of the latest published `annotation-v*` tag and must admit that published version. Only after `dart pub publish` succeeds for all three packages in topological order (`zorphy_annotation` → `zorphy` → `zorphy_migrator`) does `scripts/publish.sh` regenerate and enforce lockfiles in a fresh clone, bump the internal constraints to `^<version>`, and tag the release (`annotation-v*`, `v*`, and `migrator-v*`).

Sources: [scripts/check_version_sync.sh](scripts/check_version_sync.sh#L1-L45), [scripts/check_internal_constraints.sh](scripts/check_internal_constraints.sh#L1-L71), [scripts/publish.sh](scripts/publish.sh#L374-L418)

## Suggested Reading Progression

Having established the monorepo topology and package boundaries, continue your exploration of the Zorphy architecture by proceeding to **[The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts)**, which examines how `zorphySharedPartBuilder` traverses `package:analyzer` elements and emits colocated source files. From there, explore **[The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution)** and **[Extensible Emission via the Typed Plugin System](21-extensible-emission-via-the-typed-plugin-system)** to see how internal modules within the `zorphy` package collaborate during code generation.