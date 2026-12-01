Zorphy v3 runs as a single `build_runner` builder that transforms the analyzer's view of your source into one **colocated shared part** per library. This page traces that pipeline end to end: how the builder is registered, how it resolves analyzer `Element` objects into a polymorphic intermediate representation, how it scopes that graph down to the classes a single library actually declares, and how the composed source is written back beside its library as `<library>.zorphy.dart` (or `.g.dart`). It is the production wiring that turns zero-preset archetype annotations into compiling Dart, and it deliberately avoids build_runner's reserved `_br_/` mirror tree.

## The Builder Contract and Registration

The pipeline begins with a conventional `build_runner` builder declaration. `build.yaml` registers a single builder named `zorphy:` that maps every `.dart` input to two possible outputs and writes them as plain source, then disables `source_gen`'s auto-applied combining builder so the two never claim the same `.g.dart` files.

```yaml
builders:
  zorphy:
    target: "zorphy"
    import: "package:zorphy/builder.dart"
    builder_factories: ["zorphyBuilder"]
    build_extensions: { ".dart": [".zorphy.dart", ".g.dart"] }
    auto_apply: dependents
    build_to: source
    runs_before: ["json_serializable:json_serializable"]
```

The factory `zorphyBuilder` rejects any builder options and returns the shared-part builder. The doc comment states the design intent plainly: since 3.0.0 this is a *shared-part* builder producing one colocated `<library>.zorphy.dart` per library, written as `build_to: source` — the v2 output shape carrying v3 content — and **deliberately not** build_runner's `adds_to_library` shared part, which build_runner forces under its reserved `_br_/` tree.
Sources: [build.yaml](zorphy/build.yaml#L11-L34), [builder.dart](zorphy/lib/builder.dart#L13-L23)

The `build_extensions` map lists both `.zorphy.dart` and `.g.dart` because the builder emits *one* of them per library depending on which `part` directive the source declares. The `runs_before` and disabled combiner together guarantee Zorphy owns the generated `.g.dart` for any archetype scaffold, so a scaffolded library must not also run `json_serializable` or `built_value`.
Sources: [build.yaml](zorphy/build.yaml#L1-L9)

## Pipeline Overview

The whole transformation is a five-stage funnel. Each stage narrows the working set: from *all* libraries reachable through imports, down to *the classes this one library declares*, and finally to a single formatted source string.

```mermaid
flowchart TD
    A["build(inputId)"] --> B["Resolve LibraryElement<br/>(allowSyntaxErrors)"]
    B --> C["Same-package import closure<br/>_samePackageClosure"]
    C --> D["resolveWithCache<br/>digest-keyed IR cache"]
    D --> E["HierarchyResolver.resolveLibraries<br/>→ PolymorphicIr"]
    E --> F{"ir.hasErrors?"}
    F -- yes --> G["throw InvalidGenerationSourceError"]
    F -- no --> H["Re-root to local nodes<br/>(cross-library filter)"]
    H --> I["ArchetypeComposer.compose<br/>→ source fragment"]
    I --> J{"output.isEmpty?"}
    J -- yes --> K["return (no output claimed)"]
    J -- no --> L["Select extension<br/>(parsed part directives)"]
    L --> M["writeAsString<br/>part of + lint header"]
```

The builder is a plain `build_runner` `Builder` subclass whose `build` method orchestrates every stage. Its `buildExtensions` mirror the YAML declaration exactly, and the method short-circuits immediately if the input is not a library.
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L38-L47)

## Stage 1 — Element Resolution and the Same-Package Closure

The pipeline resolves the input into a `LibraryElement` with `allowSyntaxErrors: true`, then expands it into the **same-package import closure**: the transitive set of libraries reachable through imports that share the root library's package segment. This closure is what makes a base class declared in one file visible when a leaf that extends it lives in another file of the same package.

```dart
final inputLibrary = await resolver.libraryFor(
  buildStep.inputId,
  allowSyntaxErrors: true,
);
// Resolve the same-package import closure so transitive bases are visible.
final libraries = _samePackageClosure(inputLibrary);
```

`_samePackageClosure` walks fragments and their `libraryImports`, keeping only imported libraries whose first URI path segment matches the root's package, and deduplicating with a `seen` set. This is the mechanism that lets a leaf merge inherited fields from a base reached transitively through an intermediate library.
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L49-L54), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L146-L165)

## Stage 2 — Analyzer Elements to Polymorphic IR (with Caching)

The closure is handed to `resolveWithCache`, which returns a `PolymorphicIr` — the pure-data tree of `ZorphyNodeIr` nodes that every downstream emitter reads. The IR layer itself never emits code or mutates elements; it is built by `HierarchyResolver.resolveLibraries` from either freshly parsed declarations or cached ones.

```dart
final parsed = key == null ? null : _parsedLibraries(libraryKeys);
final ir = HierarchyResolver.resolveLibraries(
  libraries,
  parsedLibraries: parsed,
);
```

Parsing is where analyzer elements first become Zorphy data. `ArchetypeParser.parseLibrary` scans a library's classes, and `ArchetypeParser.parse` matches each class against the five v3 archetype checkers in detection order — `entity`, `state`, `intent`, `value`, `union` — reading annotation arguments through `ConstantReader.peek` so an unset argument stays `null` rather than throwing. A class carries at most one archetype annotation; the first match wins.
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L213-L217), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L31-L87), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L148-L175)

Caching is keyed by a **digest of the resolved closure**, not by a single file. `_closureDigestKey` asks the resolver for each library's `AssetId`, digests it, sorts the `path=digest` pairs, and joins them into one key. A change to *any* library in the closure changes the key and forces a re-resolve, which is exactly the invalidation semantics a cross-library hierarchy needs.

| Cache | Bound | Key | Purpose |
|---|---|---|---|
| `_irCache` | 128 entries | closure digest + library identity check | Retains the resolved `PolymorphicIr` graph across build steps |
| `_libraryIrCache` | 512 entries | per-library asset key | Reuses parsed `ArchetypeLibraryIr` across libraries that import the same base |
| Session guard | — | `root.session` identity | Clears both caches when the analyzer session changes |

The cached graph is shared **read-only**: `build` wraps `ir.nodes` in a fresh `localIr` and never mutates the cached nodes, so consumers must treat cached entries as immutable. When the session is null the cache is keyed on root identity instead, and any digest-unavailable library simply disables caching for that call.
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L167-L223), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L254-L279)

## Stage 3 — Re-Rooting to the Local Library

A single library must emit **only the classes it declares**. Emitting the whole closure graph would duplicate every cross-library class into a second shared part — a duplicate-definition error. The builder therefore walks every root's subtree, keeps nodes whose qualified name is prefixed by the input library's URI, and re-roots at the input library's *topmost* kept node (the one whose parent is declared elsewhere).

```dart
final inputPrefix = '${inputLibrary.uri.toString()}#';
bool isLocal(ZorphyNodeIr node) =>
    node.qualifiedName.startsWith(inputPrefix);
```

Crucially, the full graph stays in `localIr.nodes` so a cross-library leaf's field merge and `extends` edge still resolve against its base; only `localRoots` and the `onlyNodeQualNames` filter narrow what is *emitted* as top-level surfaces. A cross-library leaf is not a graph root, so filtering roots alone would drop it — the walk descends through non-local bases precisely to reach the local leaves beneath them.
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L63-L108)

This is the fix that a two-library fixture verifies end to end: a leaf `Circle` extends a transitive `Intermediate` which extends the cross-library `Shape`, and the leaf's constructor carries the inherited `color` field. Before this re-rooting, each library resolved in isolation and the leaf generated standalone with no `extends` and no merged payload.
Sources: [issue_278_cross_library_base_merge_test.dart](zorphy/test/generation/issue_278_cross_library_base_merge_test.dart#L1-L60)

## Stage 4 — Composition into a Source Fragment

The re-rooted `localIr` is handed to `ArchetypeComposer.compose`, the production wiring that composes every archetype's emitters into one directive-free part-file body. Composition is **archetype-aware** because each emitter owns a disjoint class surface.

```mermaid
flowchart LR
    subgraph Per non-intent root
      CE["PolymorphicClassEmitter<br/>sealed/final class shape"]
      BC["BoundaryCodecEmitter<br/>fromWire/toWire spliced in"]
      LE["LensEmitter + JsonPointerEmitter<br/>lenses & resolvePath"]
      DE["EntityDescriptorGenerator<br/>descriptor registry"]
      MP["PolymorphicPatchEmitter<br/>entity/state patches"]
      MF["MockFixtureEmitter<br/>&lt;Name&gt;MockData"]
    end
    subgraph Per intent root
      IE["IntentEmitter<br/>own class + toWire"]
    end
    subgraph Once per library
      HLP["codec helper specs"]
      TOP["&lt;Name&gt;Lenses / &lt;Name&gt;Fields /<br/>&lt;Entity&gt;Descriptor classes"]
      MAT["PolymorphicMatcherEmitter<br/>when/maybeWhen"]
      MOR["PolymorphicMorphingEmitter<br/>changeTo&lt;Sibling&gt;"]
    end
```

The composer splits roots into `codecRoots` (non-intent) and `intentRoots`, computes each node's own fields and full payload once, and then walks each hierarchy. For every non-intent root it emits the class shape with codec methods, lens registries, resolve-path resolvers, and descriptor fields spliced in through the class emitter's `extraMethods`/`extraFields` hooks, followed by patch and mock surfaces for non-generic roots.
Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L103-L122), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L278-L346)

Library-level surfaces are emitted exactly once, after the classes that own the fields referencing them: the codec's shared helper specs (only the helpers the field shapes actually call), the top-level `<Name>Lenses` accessor classes, the `<Name>Fields` descriptor classes, and the `_<Entity>Descriptor` classes. Intent hierarchies emit their own class surface through `IntentEmitter`, and matchers and sibling morphing are appended unconditionally — no legacy `generate*` toggle exists in the v3 pipeline. All fragments are joined with blank lines into the returned body.
Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L356-L434)

The composer returns an empty string when the library carries no archetype annotations (`ir.roots.isEmpty`), which lets the builder append unconditionally. The individual emitters produce `code_builder` `Spec` objects that `ZorphyEmitter` renders and formats through a single reused `DartFormatter` at an 80-column page width, falling back to raw output if a partial fragment fails to format.
Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L88-L104), [emitter.dart](zorphy/lib/src/emission/emitter.dart#L41-L57)

## Stage 5 — Colocated Part Emission

If the composed output is empty the builder returns without claiming an output — a library with no Zorphy declarations produces nothing. Otherwise it selects the file extension from the **parsed** `part` directives rather than raw source text, so a commented-out or double-quoted directive can never pick the wrong extension.

```dart
for (final fragment in inputLibrary.fragments) {
  for (final part in fragment.partIncludes) {
    final uri = part.uri;
    if (uri is! DirectiveUriWithRelativeUriString) continue;
    final name = uri.relativeUriString;
    if (name == '$baseName.g.dart') hasGPart = true;
    if (name == '$baseName.zorphy.dart') hasZorphyPart = true;
  }
}
final extension = hasGPart && !hasZorphyPart ? '.g.dart' : '.zorphy.dart';
```

The directive URI is compared against the library's own colocated basename. When a declared part matches, that extension is used. When **no** declared part matches and neither `--zorphy-extension` nor `--g-extension` is set, the builder falls back to `foo.zorphy.dart` — even if the library did not declare that part. Existing libraries keep `.zorphy.dart`; a CLI/MCP v3 scaffold that declares `part '<library>.g.dart';` receives `.g.dart`. The final write prepends a `part of '<library>';` header and a `// ignore_for_file` lint header — a comment, not a directive, so it does not disturb the `part of` line — then writes the file beside the source as a plain `build_to: source` output, never an `_br_/` mirror.
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L109-L144), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L282-L290)

## Fail-Closed Guards

The pipeline refuses to emit code it cannot make compile, surfacing each refusal as a generation-time error rather than a broken library. These guards are the quality contract of the build.

| Guard | Trigger | Behavior |
|---|---|---|
| Diagnostic gate | `ir.hasErrors` after resolution | Throws `InvalidGenerationSourceError` with rendered `ZORPHY_E00N` diagnostics |
| Pruned-field guard | A field names a node inside a generic subtree | Throws `ArgumentError` — the codec has no wire surface for it |
| CopyWith collision | A leaf's `<Name>CopyWith` interface equals a local model name | Throws `ArgumentError` (would be `duplicate_definition`) |
| Empty compose | No local archetype roots | Returns without claiming an output |

The diagnostic gate fires before any composition, converting parser diagnostics such as a missing principal key or a non-encodable intent field into a single build error. The pruned-field and copyWith-collision guards fire *during* composition, refusing generation the same way the patch surface refuses a root with no concrete subtypes.
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L56-L62), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L155-L174), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L225-L238)

## Where to Go Next

The pipeline hands a resolved `PolymorphicIr` to the composer, but *how* that graph is built from `implements`/factory-variant hierarchies is its own subject — continue to [The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution). For the same-package closure and cross-library re-rooting in depth, see [Cross-Library Hierarchies and Same-Package Import Closure Resolution](9-cross-library-hierarchies-and-same-package-import-closure-resolution). To see what each archetype's composed surface actually contains, read [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition). For the package boundaries that separate the builder from the annotation and migrator packages, return to [Monorepo Topology and Package Boundaries](6-monorepo-topology-and-package-boundaries).