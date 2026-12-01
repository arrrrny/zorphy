A Zorphy hierarchy is rarely confined to one file. A `@ZorphyValue` base declared in `base_shape.dart`, an intermediate in `intermediate.dart`, and a leaf in `circle.dart` form a **single logical graph** that the generator must resolve as a whole — while emitting only the surfaces each library actually owns. This page documents the two mechanisms that make that possible: the **same-package import closure** that assembles the library set handed to the resolver, and the **element-keyed, re-rooted emission** that splits one graph back into per-library part files. It also covers the failure mode that closure resolution cannot fix on its own — a missing sibling import in the parent library — and the source-text detector built for it.

Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L20-L56), [issue_278_cross_library_base_merge_test.dart](zorphy/test/generation/issue_278_cross_library_base_merge_test.dart#L1-L11)

## Two Distinct Closure Problems

The word "closure" names two unrelated concerns in this codebase, and conflating them is the most common source of confusion when reading the pipeline.

| Concern | Question answered | Mechanism | Failure it prevents |
| --- | --- | --- | --- |
| **Import closure** (build-time) | Which `LibraryElement`s must be parsed to see this library's ancestors? | BFS over `fragment.libraryImports`, gated to the root package | A leaf generating standalone: no `extends Base`, no inherited fields |
| **Cross-entity import closure** (source-level) | Does the parent library `import` the sibling file a `$Type` field refers to? | Regex scan of source text + import URIs | `InvalidType` / `argument_type_not_assignable` in the emitted part |

The first is a resolution-scope problem solved by widening the input set. The second is a Dart language constraint problem: a `part` file cannot carry its own `import` directives, so the generated `<name>.zorphy.dart` inherits imports — or the lack of them — from its parent library. The resolver cannot repair a missing import; it can only report it.

Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L53-L54), [cross_entity_import_detector.dart](zorphy/lib/src/analysis/cross_entity_import_detector.dart#L1-L19)

## Same-Package Import Closure: The Breadth-First Walk

The builder resolves the input library plus everything reachable from it **within the same package**, using an explicit worklist rather than recursion. The traversal is deliberately iterative and identity-deduplicated, so a diamond import graph terminates after one visit per library.

```mermaid
flowchart TD
    A["resolver.libraryFor(inputId)"] --> B["rootPackage = root.uri.pathSegments.first"]
    B --> C{"pending isNotEmpty?"}
    C -- no --> Z["return result"]
    C -- yes --> D["library = pending.removeLast()"]
    D --> E["result.add(library)"]
    E --> F["for each fragment.libraryImports"]
    F --> G{"importedLibrary == null?"}
    G -- yes --> F
    G -- no --> H{"first path segment == rootPackage?"}
    H -- no --> F
    H -- yes --> I{"seen.add(importedLibrary)?"}
    I -- false --> F
    I -- true --> J["pending.add(importedLibrary)"]
    J --> C
```

Three properties of this walk carry architectural weight. **Package gating** compares only the first URI path segment, which for a `package:` URI is the package name — so `package:zorphy_annotation/...` is excluded from a consumer's closure, and only first-party libraries widen the graph. **Identity deduplication** uses a `Set<LibraryElement>`, not a set of URIs, so two distinct libraries that happen to share a name string are both visited. **Transitivity is free**: because every visited library's own imports are enqueued, a leaf that imports only the intermediate still pulls in the base two hops away — the exact shape issue #278 was filed for.

Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L146-L165), [issue_278_cross_library_base_merge_test.dart](zorphy/test/generation/issue_278_cross_library_base_merge_test.dart#L1-L11)

## One Graph, Many Libraries: Element-Keyed Resolution

`HierarchyResolver.resolveLibraries` is the single entry point that walks `implements $Parent` links; `resolveLibrary` and `resolveClass` are thin wrappers over it, so a one-library call and a closure-wide call produce structurally identical graphs. The internal node bookkeeping is keyed by `ClassElement` — never by name — because two libraries in one closure may legitimately declare the same class name.

The public IR exposes names only, but it resolves the collision by keying `nodes` on a **qualified name** of the form `libraryUri#ClassName`. A rule that dedupes a graph walk on the bare class name reintroduces the collapse: the first `$UiState` marks the name visited and every other library's version is dropped unexamined — a defect the lint suite pins explicitly.

| Key | Scope | Collision behaviour |
| --- | --- | --- |
| `ClassElement` (internal `_Declaration` map) | resolver only | exact — element identity |
| `libraryUri#ClassName` (`PolymorphicIr.nodes`) | public IR | exact — both nodes retained |
| `cleanName` (`nodeFor`, `rootFor`) | convenience lookup | first match wins in a multi-library graph |

Phase 1 links each child to its **nearest** archetype-annotated supertype. Because `allSupertypes` is ordered nearest-first, a three-level tree links `$ZfaButtonNode → $InteractiveUiNode` rather than short-circuiting to the root, and transitivity falls out of the graph instead of a second walk. Union factory targets are then linked explicitly, since a redirecting factory target need not `implements` the union at all.

Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L41-L59), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L104-L137), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L501-L517)

```mermaid
flowchart LR
    subgraph lib_a["base_shape.dart"]
        S["$Shape<br/>color"]
    end
    subgraph lib_b["intermediate.dart"]
        I["$Intermediate<br/>implements $Shape"]
    end
    subgraph lib_c["circle.dart"]
        C["$Circle<br/>implements $Intermediate<br/>radius"]
    end
    S -->|"link (nearest annotated)"| I
    I -->|"link (nearest annotated)"| C
    S -.->|"transitive superTypes"| C
```

Sources: [base_shape.dart](zorphy/example/lib/crosslib/base_shape.dart#L1-L9), [intermediate.dart](zorphy/example/lib/crosslib/intermediate.dart#L1-L9), [circle.dart](zorphy/example/lib/crosslib/circle.dart#L1-L11)

## Re-Rooting: Which Library Owns Which Surface

Resolving the closure is only half the problem. If every library in the closure emitted the whole graph, every cross-library class would be duplicated into a second part file — a duplicate-definition error. The builder therefore partitions the resolved graph by **declaring library**, using the qualified-name prefix `<libraryUri>#`.

The partition walks each root's subtree and keeps nodes whose qualified name starts with the input library's prefix. A node is promoted to a local root when its parent is *not* local — which is precisely the cross-library leaf case: such a leaf is not a graph root, so filtering `ir.roots` alone would silently drop it. Crucially, the descent is unconditional: a non-local base is skipped as an emission target but still traversed, because its local children are exactly what this library must emit.

The full graph stays in `ir.nodes` while `roots` is narrowed. That split is what lets the composer resolve the leaf's inherited-field merge and its `extends` edge against the base, while `onlyNodeQualNames` restricts the top-level per-node surfaces (`<Name>Lenses`, `<Name>Fields`, `_<Entity>Descriptor`) to locally declared nodes. The base's own surfaces belong to the base's library and are not repeated.

Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L63-L108), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L88-L103), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L182-L195)

| Graph view | Contents | Purpose |
| --- | --- | --- |
| `ir.nodes` (full) | every closure node, qualified-keyed | field merge, `extends` edge, codec node classification |
| `localIr.roots` | input-local topmost nodes | class / codec / patch / mock surfaces |
| `onlyNodeQualNames` | input-local qualified names | per-node descriptor, lens, and fields surfaces |

The observable contract is asserted end-to-end against real `build_runner` output: `Circle extends Intermediate` with `required this.color` in the constructor, `@override final String color;` on the leaf, `CircleCopyWith implements IntermediateCopyWith` for return-type covariance, and a standalone `Shape` root still emitted from its own library.

Sources: [issue_278_cross_library_base_merge_test.dart](zorphy/test/generation/issue_278_cross_library_base_merge_test.dart#L48-L102), [issue_278_cross_library_base_merge_test.dart](zorphy/test/generation/issue_278_cross_library_base_merge_test.dart#L172-L182)

## Closure-Scoped Caching

Because every library in a closure resolves the same graph, the builder caches aggressively — but keys the cache on the **closure**, not the input library. The digest key is the sorted, `|`-joined set of `<assetPath>=<digest>` pairs for every library in the closure, so a change to a base two hops away invalidates the leaf's cached IR.

Two layered caches sit behind that key: resolved `PolymorphicIr` graphs (bounded at 128 entries) and per-library `ArchetypeLibraryIr` parse results (bounded at 512), the latter reused across libraries that import the same base. Both are cleared when the analyzer session changes, and the cache also verifies that the retained `LibraryElement` identities still match the current closure — a digest hit with different element identities is treated as a miss. Cached graphs are shared read-only: `build` wraps `ir.nodes` in a fresh `PolymorphicIr` and never mutates cached nodes.

Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L167-L232), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L254-L279), [shared_part_builder_cache_test.dart](zorphy/test/parser/shared_part_builder_cache_test.dart#L46-L76)

## Inherited Values Across the Boundary

A cross-library child must carry the root's inherited values, not merely its name — an earlier generation of the resolver produced children who resolved structurally but arrived with `principalKey` unset. Resolution therefore proceeds in two passes: a bottom-up pass that resolves each subtree so a parent's leaf list is assembled from already-resolved children, carrying `principalKey`, `replaySafe`, and `discriminatorKey` downward with the node's own value winning where present for `principalKey` and `replaySafe`; then a top-down pass that rewrites `superTypes` from resolved ancestor nodes and stamps `root`. Note that the top-down pass stamps each node with its **immediate parent** as `root` (`_finalizeNode` passes the just-finalized node to its children), not the hierarchy root — so for `Shape → Intermediate → Circle`, `Circle.root` is `Intermediate`, not `Shape`, even though the IR defines `root` as the hierarchy root.

The `discriminatorKey` rule is hierarchy-wide by construction: the **root** owns it and a subtype's own `discriminator:` argument cannot change it, because a hierarchy dispatching on two keys could never round-trip. `copyWith` uses an `_unset` sentinel for `principalKey` and `replaySafe` so a node moving out of an entity or intent hierarchy can clear an inherited key rather than being stuck with `??` semantics.

Diagnostics are resolved on the same closure-wide graph, so `ZORPHY_E001` (missing/invalid principal key), `ZORPHY_E002` (mixed archetypes, including a union variant that also implements a *different* root), `ZORPHY_E003` (duplicate discriminator value), and the intent payload checks all fire identically whether the hierarchy spans one library or four.

Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L562-L693), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L695-L762), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L489-L515)

## When Closure Resolution Is Not Enough: Missing Sibling Imports

Closure widening assumes the analyzer can resolve the import in the first place. When a parent library forgets `import 'artifact_ref/artifact_ref.dart';`, the resolved `FieldElement.type` degrades to `InvalidType` or `dynamic` — precisely the condition that needs flagging. Source-text scanning catches the type name the analyzer can no longer see.

`CrossEntityImportDetector` is a pure function over source text with no analyzer dependency. It pre-filters on the presence of `@Zorphy`, collects declared class names (in both `$Type` and `Type` forms) to exclude self-references, matches field types beginning with `$`, and checks each against the scanned import URIs using a canonical `<snake>/<snake>.dart` suffix match. The result renders as a guidance comment for the top of the generated part file. Import-URI scanning is hand-rolled rather than delegated to `libraryImports` because that API differs between analyzer 13.x and 14.x.

Sources: [cross_entity_import_detector.dart](zorphy/lib/src/analysis/cross_entity_import_detector.dart#L93-L104), [cross_entity_import_detector.dart](zorphy/lib/src/analysis/cross_entity_import_detector.dart#L124-L219), [cross_entity_import_detector.dart](zorphy/lib/src/analysis/cross_entity_import_detector.dart#L228-L303)

```mermaid
flowchart TD
    A["source text"] --> B{"contains '@Zorphy'?"}
    B -- no --> E["empty result"]
    B -- yes --> C["collect declared class names<br/>(skip self-references)"]
    C --> D["regex: (?:final )?\$[A-Z]\\w*"]
    D --> F["strip \$ to concrete name → snake_case"]
    F --> G["scan import URIs<br/>(comment/string aware)"]
    G --> H{"uris match '&lt;snake&gt;/&lt;snake&gt;.dart$'?"}
    H -- yes --> I["no guidance"]
    H -- no --> J["emit '// \$Type -> import ...'"]
```

## Cross-Library Type Recovery

One further wrinkle is specific to hierarchies split across libraries: a field whose type names a class from a sibling library can surface as `InvalidType` even when the import exists, because the analyzer resolves the library graph in the order build_runner hands it over. The resolver recovers the source-declared type text whenever an `InvalidType` appears anywhere in the type — including nested inside a type argument such as `List<AppFailure>` — and the lookup walks mixin, enum, and extension-type members, not only classes. This preserves nullable generic `?` suffixes in generated constructors that would otherwise be silently dropped.

Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L489-L499), [declared_type_text.dart](zorphy/lib/src/parser/declared_type_text.dart#L1-L1)

## Operational Checklist

| Symptom | Root cause | Where to look |
| --- | --- | --- |
| Leaf generates with no `extends`, no inherited fields | library resolved in isolation, not via closure | `_samePackageClosure` package gate |
| Base's lenses/fields duplicated into the leaf's part | `onlyNodeQualNames` not applied | re-rooting partition + composer filter |
| `InvalidType` on a `$Type` field in the generated part | parent library missing the sibling import | `CrossEntityImportDetector` guidance comment |
| Same-named classes in two libraries, one missing from output | a walk deduped on bare class name | qualified-name keying |
| `invalid_override` on a cross-library `copyWith` getter | child CopyWith interface not implementing the parent's | re-rooted composer + covariance test |
| Stale IR after editing a base two hops away | cache keyed on the input library instead of the closure | `_closureDigestKey` |

Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L53-L108), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L254-L279), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L553-L560)

## Where To Go Next

The graph this page describes is produced by the resolver and consumed unchanged by every emitter — see [The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution) for the IR's node model and diagnostic contract, and [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition) for how `ArchetypeComposer` turns a re-rooted `PolymorphicIr` into the per-library surfaces. For the pipeline that invokes this builder and the colocated part-file convention it writes, read [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts); for package boundaries and why the closure is package-gated at all, read [Monorepo Topology and Package Boundaries](6-monorepo-topology-and-package-boundaries).