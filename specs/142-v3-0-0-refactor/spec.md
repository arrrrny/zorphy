# Feature Specification: Zorphy 3.0.0 — Zero-Preset Archetypes + Colocated Shared Part

**Feature Branch**: `142-v3-0-0-refactor`
**Created**: 2026-11-16
**Status**: Implemented — describes the architecture that ships (reconciled with the merged builder in #309 and the zero-preset direction in #233; reviewed source baseline `7804c9aa78897ff34b6d3f4a9eb9cd5ea40e49ae`).
**Input**: User request — a 3.0.0 major that collapses per-class generated files into one colocated part per library and replaces preset/feature-flag selection with declarative archetypes.

## Summary

Zorphy 3.0.0 ships two coupled deliverables, both now implemented:

1. **Colocated shared-part generation.** A single `<library>.zorphy.dart` part is emitted beside each source library via a plain `build_to: source` builder (`zorphySharedPartBuilder`). All entities in a library share one part, so cross-entity polymorphic dispatch is a single compilation unit and N per-class files collapse into one. The output is colocated with its source (the v2-lineage shape) — the retired `lib/_br_/` mirror tree does not return.
2. **Zero-preset archetypes.** A class is annotated with exactly ONE archetype that names what the class IS — `@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`, `@ZorphyIntent` (plus `@ZorphyState` for mutable composed state). Polymorphism is declarative (`discriminator`, `explicitSubTypes`, `principalKey`); there are no presets and no `generate*` feature flags to fall out of sync.

Both are breaking (`3.0.0`) and ship together so adopters get one migration.

## Why this shape (evidence)

- The shipped builder is authoritative: `zorphy/lib/src/shared_part_builder.dart` writes `buildStep.inputId.changeExtension('.zorphy.dart')` as a plain `build_to: source` output. It does NOT use build_runner's `adds_to_library` shared part, because build_runner forces that output under its reserved `_br_/` tree regardless of the consumer's `part` directive — the exact mirror tree #309 retires.
- The archetype surface is authoritative: `zorphy_annotation/lib/src/archetypes.dart` drops every preset and every `generate*` toggle. The five archetypes are `@ZorphyEntity`, `@ZorphyState`, `@ZorphyUnion`, `@ZorphyIntent`, `@ZorphyValue`.
- Current CI (`analyzer_compat` in `.github/workflows/ci.yaml` and `dart.yml`) pins analyzer **14** only; the published constraint is `analyzer: ^14.0.0` in `zorphy/pubspec.yaml` and `zorphy_migrator/pubspec.yaml`.

## Scope

### In scope
- The colocated shared-part builder (`zorphySharedPartBuilder`) and its `build.yaml` wiring (`build_extensions: { ".dart": [".zorphy.dart"] }`, `build_to: source`).
- The zero-preset archetype annotations and the generator that consumes them.
- The `part '<library>.zorphy.dart';` directive the CLI template emits (`EntityTemplateGenerator.sharedPartUri`).
- Documentation that teaches this architecture (this spec, the task ledger, `AGENTS.md`, the quickstart).

### Out of scope
- Builder behavior changes (the builder is the evidence; this spec documents it, it does not change it).
- Reintroducing presets or feature flags.
- Restoring analyzer 13 support.
- Broad website rewrites unrelated to these contradictions.

## Requirements

### Functional
- **FR-1**: The generator emits exactly one colocated `<library>.zorphy.dart` part per library, written as a plain `build_to: source` output beside the source library. There is no per-class output file and no `_br_/` mirror tree.
- **FR-2**: All generated members remain available with the same runtime semantics as 2.x (copyWith, equality, patch, boundary codec, mock/fixture, lenses, JSON pointer).
- **FR-3**: A class carries exactly one zero-preset archetype (`@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`, `@ZorphyIntent`, `@ZorphyState`). No preset and no `generate*` toggle exists.
- **FR-4**: The same-package import closure is resolved so transitive bases in other libraries of the same package are visible; each library emits ONLY the classes it declares (no duplicate definitions), with cross-library bases resolved into `superTypes` and the `extends` edge.
- **FR-5**: Emission is local-node scoped: a library emits its own topmost kept node and input-local descendants, never the whole graph.
- **FR-6**: The CLI `create` template writes `part '<library>.zorphy.dart';` pointing at the colocated file (`EntityTemplateGenerator.sharedPartUri`).

### Non-functional
- **NFR-1**: Shared-part output is deterministic and `dart_style`-formatted, carrying the `// ignore_for_file` header the legacy `PartBuilder` prepended.
- **NFR-2**: Resolution is cached with bounded caches (retained IR graphs and parsed libraries are capped and cleared, never unbounded), so a multi-library build does not grow memory without limit.
- **NFR-3**: Analyzer compatibility matches actual CI and the published constraint: analyzer 14 only (`^14.0.0`).

## Success Criteria

- An agent reading only this spec, the task ledger, and `AGENTS.md` can implement or review v3 without choosing between contradictory contracts.
- `cd zorphy && dart test test/parser/shared_part_builder_cache_test.dart` is green.
- `cd zorphy && dart analyze` is clean.
- The existing shared-part, migration, analyzer-14, and release-guard tests remain green.

## Decision history (as-built)

- **#309** shipped the colocated `<library>.zorphy.dart` output and retired the `lib/_br_/` mirror tree. This is the authoritative output shape.
- **#233** established the zero-preset archetype direction (one archetype per class, declarative polymorphism, no presets/flags).
- **#226** wired the v3 archetypes into the production `build_runner` pipeline.
- Reviewed source baseline: `7804c9aa78897ff34b6d3f4a9eb9cd5ea40e49ae`.

## Build example (as-built)

`zorphy/build.yaml` wires the builder that ships:

```yaml
builders:
  zorphy:
    target: "zorphy"
    import: "package:zorphy/builder.dart"
    builder_factories: ["zorphyBuilder"]
    build_extensions: { ".dart": [".zorphy.dart"] }
    auto_apply: dependents
    build_to: source
    runs_before: ["json_serializable:json_serializable"]
```

`zorphyBuilder` returns `zorphySharedPartBuilder(options)`, which writes
`buildStep.inputId.changeExtension('.zorphy.dart')` beside the input library as a
plain source output.

---

## Superseded design (rejected — do NOT implement)

The following is retained ONLY as decision history. It is the pre-merge draft
this spec replaced; none of it is an active requirement, and no task may instruct
an agent to implement it. The merged builder does the opposite, deliberately.

- **Rejected: `.zorphy.part` extension + `LibrarySourceSink`.** The draft proposed
  a single `.zorphy.part` per library written through build_runner's
  `BuildStep.librarySourceSink` (`adds_to_library`). This was rejected because
  build_runner forces that output under its reserved `_br_/` tree regardless of
  the consumer's `part` directive — the mirror tree #309 retires. The shipped
  builder writes a colocated `.zorphy.dart` as a plain `build_to: source` output
  instead.
- **Rejected: `enhanced-parts` experiment requirement.** The draft gated shared
  parts on the `enhanced-parts` experiment. The shipped colocated part needs no
  such experiment; requiring it is obsolete.
- **Rejected: lean/standard/full `ZorphyPreset` + `generate*` flags and a
  `zorphy_migrator lean` auto-migration command.** The draft proposed a
  `ZorphyPreset { lean, standard, full }` selection tool. v3 dropped every preset
  and every `generate*` toggle (#233); a class carries one archetype and there is
  nothing to auto-select. No `lean` subcommand exists in `zorphy_migrator` — its
  only command is `migrate` (the v2 -> v3 codemod).
- **Rejected: analyzer 13.x coverage.** CI pins analyzer 14 only; the published
  constraint is `^14.0.0`.