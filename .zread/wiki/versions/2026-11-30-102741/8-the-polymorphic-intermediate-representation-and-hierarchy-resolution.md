In Zorphy v3, code generation is separated into a strict, unidirectional pipeline where source code is first lowered into a pure, immutable **Polymorphic Intermediate Representation (IR)** before any `code_builder` emission occurs. The polymorphic IR eliminates the structural divergence between sealed classes declared via `implements $Parent` and closed unions declared via `@ZorphyUnion` redirecting factories, normalizing every annotated declaration into a unified graph of `ZorphyNodeIr` objects. By resolving parent-child edges, transitive supertypes, inherited wire discriminators, principal keys, and replay-safety policies in isolation from the analyzer element model, the IR provides a deterministic, cacheable, and element-free contract for all downstream emitters and plugins.
Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L1-L16), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L1-L16)

## Architectural Position and Design Invariants

The polymorphic IR sits at the boundary between static source analysis and target code synthesis. Upstream, `ArchetypeParser` inspects `ClassElement` instances resolved by the Dart Analyzer and extracts annotation constants; downstream, `ArchetypeComposer` and the typed plugin system consume the resolved graph without ever touching an analyzer element or mutating source metadata. Three foundational invariants govern this layer: **structural unification** (both `@ZorphyUnion` redirecting factories and `implements $Parent` hierarchies lower to identical `ZorphyNodeIr` trees), **element isolation** (`ClassElement` references never escape `HierarchyResolver` into the public IR), and **strict immutability** (every resolved node is an unmodifiable value object that can be safely cached and shared read-only across concurrent `build_runner` steps).
Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L1-L16), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L1-L9), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L28-L44)

The following diagram illustrates the module interaction between annotation definitions, the archetype parser, the hierarchy resolver, and downstream IR consumers:

```mermaid
graph TD
    Ann["Source Annotations (@ZorphyEntity, @ZorphyState, @ZorphyUnion, @ZorphyIntent, @ZorphyValue)"]
    AP["ArchetypeParser\n(parseLibrary / unionVariants / classMemberBodies)"]
    DTT["declaredTypeText\n(Source-Level Type Recovery)"]
    HR["HierarchyResolver\n(4-Phase Graph Construction & Diagnostics)"]
    PIR["PolymorphicIr\n(Immutable Map<String, ZorphyNodeIr> + Roots + Diagnostics)"]
    NIr["ZorphyNodeIr & ZorphyFieldIr\n(Qualified Names, Edges, Inherited Metadata)"]
    Lint["NoBoolFlagsLint\n(ZORPHY_LINT_NO_BOOL_FLAGS)"]
    SPB["_ZorphySharedPartBuilder\n(Closure Resolution & Read-Only Caching)"]
    AC["ArchetypeComposer & ZorphyPlugin\n(Emission & Typed Plugin Introspection)"]

    Ann --> AP
    Ann --> DTT
    AP --> DTT
    AP --> HR
    DTT --> HR
    HR --> Lint
    Lint --> PIR
    HR --> PIR
    PIR --> NIr
    SPB --> HR
    SPB --> AC
    PIR --> AC
    NIr --> AC
```

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L1-L100), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L142-L175), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L38-L108)

## Core IR Data Structures and Node Taxonomy

The top-level container of the resolved graph is `PolymorphicIr`, which holds three immutable collections: `nodes` (a map of every node in the resolved library set keyed by its cross-library qualified name `libraryUri#ClassName`), `roots` (the ordered list of hierarchy root nodes that have no annotated supertype), and `diagnostics` (all compile-time errors and lints discovered during resolution). Because `nodes` is keyed by `qualifiedName` rather than bare class names, multiple libraries within the same compilation closure can declare identically named classes (such as `$UiState` in two different files) without one entry silently overwriting another. Lookup helpers `rootFor(cleanName)` and `nodeFor(className)` provide convenient access for single-library callers and emitter passes.
Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L553-L608), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L283-L294)

Each node in the graph is represented by `ZorphyNodeIr`, which tracks dual naming (`className` retaining the author's `$` or `$$` prefix and `cleanName` stripped of `$` characters for generated Dart output), its lowered `ArchetypeKind`, its topological position in the hierarchy (`isSealedRoot`, `isAbstractIntermediate`, `isConcreteLeaf`), its resolved graph edges (`superTypes`, `directSubTypes`, `allConcreteLeaves`, `root`), and its inherited hierarchy metadata (`discriminatorKey`, `discriminatorValue`, `principalKey`, `replaySafe`). To bridge the gap between immutable graph construction and multi-pass tree finalization, `ZorphyNodeIr.copyWith` uses a private `const Object _unset = Object()` sentinel for nullable inherited properties (`principalKey` and `replaySafe`), allowing the resolver to explicitly clear an inherited value to `null` rather than being forced by the null-coalescing operator (`??`) to retain a stale ancestor value.
Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L18-L20), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L345-L487), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L489-L551)

Union-specific metadata is attached directly to `ZorphyNodeIr` rather than requiring a separate node class. When a class is annotated with `@ZorphyUnion`, the root node sets `isUnion = true` (and propagates `isUnion = true` to all of its variant leaves) and carries `variantFactories` (`List<ZorphyVariantFactoryIr>`) for redirecting factory constructors, `userMembers` (`List<ZorphyUserMemberIr>`) for static methods and body factory constructors, and `variantsWithoutFromTrusted` (`Set<String>`) to track which leaf variants require `.fromTrusted(...)` redirection in forwarded factory bodies. A critical distinction encoded in `ZorphyVariantFactoryIr` is `hasDeclaredParameters`: because an empty parameter list `[]` is ambiguous between an explicit zero-argument factory (`factory $State.idle() = $Idle;`) and a hand-built IR lacking analyzer metadata, `hasDeclaredParameters` prevents the emitter from erroneously re-deriving required parameters from the variant's fields when the source factory declared none.
Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L215-L261), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L263-L343), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L451-L487)

Fields declared on a node are lowered into `ZorphyFieldIr` instances, preserving both the semantic API shape and the metadata required by downstream wire codecs and mock seeders. While `type` holds the source type text and `isNullable` records whether the source field had a trailing `?`, `emitsQuestionMark` (`isNullable && !suppressQuestionMark`) separates API nullability from type-text rendering so that nullable-bounded generic parameters are not accidentally suppressed. `ZorphyFieldIr` also captures `constructorDefault` (source default values needed when redirecting to a `fromTrusted` constructor that requires all non-nullable fields), `isDomainBool` (the `@ZorphyDomainBool()` exemption marker), `isEnum` and `enumValues` (for direct enum fields), and `enumElementTypes` (a set of enum type names extracted recursively from collection type arguments such as `List<AccountTier>` or `Map<String, AccountTier>`).
Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L115-L213), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L353-L463)

The following table summarizes the structural properties of `ZorphyNodeIr` and their roles across the compilation pipeline:

| Property / Field | Type | Scope & Inheritance Rule | Primary Downstream Role |
| :--- | :--- | :--- | :--- |
| `className` / `cleanName` | `String` | Declared identifier (`$Foo`) vs. emitted identifier (`Foo`) | Separates source declaration tokens from generated class symbols |
| `qualifiedName` | `String` | `libraryUri#ClassName`; unique across multi-library closures | Keys `PolymorphicIr.nodes` and filters library-local emission |
| `archetype` | `ArchetypeKind` | `entity`, `state`, `intent`, or `value` (`union` lowers to `value`) | Dispatches composer branches (patches, intents, codecs, matchers) |
| `isSealedRoot` | `bool` | `true` if and only if the node has no parent in `parents` | Marks the top-level `sealed class` declaration in emitted Dart |
| `isAbstractIntermediate` | `bool` | `true` if the node has both a parent and wired children | Triggers intermediate `typedef` / base class handling |
| `isConcreteLeaf` | `bool` | `true` if and only if `wiredChildrenList.isEmpty` | Identifies instantiable classes regardless of `abstract` keyword |
| `discriminatorKey` | `String` | Root-owned (`'kind'` by default); inherited by all descendants | Ensures a single canonical JSON tag across the entire hierarchy |
| `discriminatorValue` | `String` | `snakeCaseName(cleanName)` computed at node creation | Wire tag value matched during polymorphic JSON dispatch |
| `principalKey` | `String?` | Non-null on `ArchetypeKind.entity` nodes; inherited down the tree | Identity field for `ZorphyEntityBase` equality and hashing |
| `replaySafe` | `bool?` | Non-null on `ArchetypeKind.intent` nodes; leaf override wins | Controls replay safety on generated intent envelopes |

Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L23-L38), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L351-L400), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L163-L187)

## Archetype Lowering and Annotation Extraction

Before hierarchy resolution begins, `ArchetypeParser` reads class-level and member-level metadata from resolved `ClassElement` objects into `ArchetypeDeclaration` and `ArchetypeLibraryIr` bundles. Each of the five source annotations (`@ZorphyEntity`, `@ZorphyState`, `@ZorphyUnion`, `@ZorphyIntent`, `@ZorphyValue`) is mapped to a `ZorphyArchetype` type checker targeting `package:zorphy_annotation/src/archetypes.dart`. Crucially, `ZorphyArchetype.union` maps directly to `ArchetypeKind.value` while setting `isUnion = true` on the `ArchetypeDeclaration`, ensuring that a closed union carries no principal key and shares the exact same `ArchetypeKind` as immutable value objects. All annotation arguments are read via `ConstantReader.peek(...)`, which returns `null` for unset optional arguments rather than throwing.
Sources: [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L27-L132), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L177-L209), [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L18-L100)

For `@ZorphyUnion` declarations, `ArchetypeParser` extracts variant classes and user members by inspecting constructor elements rather than scanning raw source strings. Redirecting factory constructors (`factory $AsyncStatus.loading() = $Loading;`) expose `redirectedConstructor?.enclosingElement`, which identifies the target variant `ClassElement` and captures the factory's formal parameters into `ZorphyVariantFactoryIr`. Body factory constructors (`factory $AppFailure.from(...) { ... }`) and `static` methods have no `redirectedConstructor` and are instead lowered into `ZorphyUserMemberIr`, pairing their structured signature from the element model with their original block or expression body text extracted from the parsed compilation unit via `classMemberBodies`.
Sources: [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L211-L261), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L263-L343), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L379-L433)

Type text extraction relies on `declaredTypeText` to handle cases where the analyzer produces an `InvalidType`—which occurs when a cross-library sealed base or union is referenced as a type or type argument before part files are resolved. When `_containsInvalidType` detects an `InvalidType` at the top level or nested inside generic type arguments, `declaredTypeText` parses the fragment's source compilation unit and recovers the exact source token at the member's byte offset. This guarantees that a field typed `List<AppFailure>` or `$CrossLibNode` preserves its original source syntax rather than emitting `InvalidType` or `dynamic`.
Sources: [declared_type_text.dart](zorphy/lib/src/parser/declared_type_text.dart#L8-L35), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L489-L499)

## The Four-Phase Hierarchy Resolution Pipeline

`HierarchyResolver.resolveLibraries` constructs the complete `PolymorphicIr` graph through four sequential phases. Internal bookkeeping is keyed strictly by `ClassElement` inside a private `_Declaration` wrapper (`_Declaration(ClassElement element, ZorphyNodeIr node)`), ensuring that same-named classes across different libraries remain distinct throughout edge construction and only collapse to `qualifiedName` keys when the final `PolymorphicIr` is assembled.

```mermaid
flowchart TD
    Start(["HierarchyResolver.resolveLibraries(libraries)"]) --> Parse["Parse Libraries via ArchetypeParser\n& Synthesize Union Variant Declarations"]
    Parse --> P1["Phase 1: Parent-Child Edge Linking\n(_nearestAnnotatedSupertype + unionVariants)"]
    P1 --> P2["Phase 2: Depth-First Subtree Wiring\n(wire directSubTypes & pre-stub superTypes)"]
    P2 --> P3a["Phase 3a: Bottom-Up Subtree Resolution\n(_resolveSubtree: inherit discriminatorKey, principalKey, replaySafe; check E001/E002)"]
    P3a --> P3b["Phase 3b: Top-Down Finalization\n(_finalizeNode: stamp root, finalize superTypes, resolve variantsWithoutFromTrusted)"]
    P3b --> P4["Phase 4: Hierarchy-Wide Diagnostic Sweeps\n(E003 Duplicate Discriminators, E004/E005 Intent Payload, NoBoolFlagsLint, Refused Union Edges)"]
    P4 --> Ret(["Return Immutable PolymorphicIr"])
```

Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L56-L102), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L104-L295)

### Phase 1: Parent-Child Edge Linking and Synthetic Leaf Lowering

In Phase 1, every archetype-annotated class is lowered into an initial `ZorphyNodeIr` via `_nodeFor`. If a class is a `@ZorphyUnion` root, `ArchetypeParser.unionVariants` extracts its redirecting factory targets and registers a synthetic leaf declaration (`isSyntheticLeaf: true`) for any variant class that does not carry its own archetype annotation, inheriting the union's `discriminator` and lowering to `ZorphyArchetype.value`. Parent edges are then established in two passes: first, every declared class is linked to its **nearest archetype-annotated supertype** (`_nearestAnnotatedSupertype`, which walks `element.allSupertypes` in nearest-first order so multi-level trees link `$ZfaButtonNode -> $InteractiveUiNode` rather than skipping directly to `$UiNode`); second, union variant targets are explicitly linked to their union root via `link(variant, unionRoot)`. If a variant already has a parent from Phase 1a, `link` records the conflict in `refusedParents` rather than silently overwriting the existing edge—unless the variant's `implements` parent is its own union root, which is the standard pattern for body-factory unions.
Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L104-L142), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L296-L340), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L501-L517)

### Phase 2: Depth-First Subtree Wiring

Phase 2 traverses downward from each root via an internal recursive `wire(element)` function. Because `wire` recurses into `children[element]` before constructing the parent node via `copyWith`, every child's intermediate structure is built before its parent assembles `directSubTypes` and `allConcreteLeaves`. During this phase, `superTypes` is populated with transitive pre-wiring stub nodes (`_transitiveStubs`) so that early structural checks have an ancestor chain to inspect, while `isSealedRoot` is set to `!parents.containsKey(element)`, `isAbstractIntermediate` is set to `parents.containsKey(element) && wiredChildrenList.isNotEmpty`, and `isConcreteLeaf` is set to `wiredChildrenList.isEmpty`. Gating `isConcreteLeaf` on childlessness rather than the source `abstract` modifier is essential because real consumer classes declare body-less getters (`String get id;`) as `abstract class $Leaf implements $Root`, yet the generated `Leaf` class is concrete and instantiable.
Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L144-L195), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L519-L540)

### Phase 3: Two-Pass Inheritance Resolution and Root Stamping (3a & 3b)

Inheritance resolution requires two distinct traversals because immutable nodes cannot be mutated in place once a parent and child reference each other. **Phase 3a (`_resolveSubtree`)** operates bottom-up (resolving all children before rebuilding the current node) and propagates three hierarchy-wide properties downward: `discriminatorKey` is inherited strictly from the root (`inheritedDiscriminatorKey ?? node.discriminatorKey`), preventing a subtype from overriding the wire dispatch key; `principalKey` is inherited only across `ArchetypeKind.entity` nodes (`node.principalKey ?? inheritedPrincipalKey`) and forced to `null` on non-entity archetypes; and `replaySafe` is inherited only across `ArchetypeKind.intent` nodes (`node.replaySafe ?? inheritedReplaySafe`), allowing an intent leaf to override its root's replay-safety baseline. Phase 3a also runs the `ZORPHY_E002` mixed-archetype check and the `ZORPHY_E001` principal key check on entity roots.
Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L562-L693), [test/parser/polymorphic_ir_test.dart](zorphy/test/parser/polymorphic_ir_test.dart#L350-L468)

**Phase 3b (`_finalizeNode`)** then walks top-down from each root, stamping `root` onto every node in the subtree and rebuilding `superTypes` from the now-fully-resolved ancestor map (`_transitiveSupertypeElements`). After recursing into children, `_finalizeNode` performs a second `copyWith` on the parent node so that `directSubTypes` and `allConcreteLeaves` point to the finalized child nodes (whose `root` and `superTypes` have been stamped). During this pass, if the node `isUnion`, `ArchetypeParser.unionVariantsWithoutFromTrusted` inspects the union's direct child elements and records the `cleanName` of every variant whose source class lacks a `fromTrusted` constructor.
Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L695-L762), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L271-L294)

### Phase 4: Graph-Wide Diagnostic and Lint Verification (4, 4b, 4c)

Once the node graph is finalized, Phase 4 runs hierarchy-wide validation passes across `resolvedRoots`: Phase 4 checks `ZORPHY_E003` (duplicate snake_case `discriminatorValue`s within a single hierarchy), Phase 4b checks `ZORPHY_E004` and `ZORPHY_E005` on `@ZorphyIntent` payloads, Phase 4c runs `NoBoolFlagsLint.check` (`ZORPHY_LINT_NO_BOOL_FLAGS`), and a final loop inspects `refusedParents` to report `ZORPHY_E002` when a union variant's `implements` edge points to a different hierarchy root than its union root.
Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L227-L294)

## Compile-Time Diagnostic Gates and Static Analysis Rules

All diagnostics produced during hierarchy resolution are represented by `ZorphyDiagnostic`, which pairs a stable `ZorphyDiagnosticCode` enum value with a `codeName` wire string (`ZORPHY_E001`..`ZORPHY_E005`, `ZORPHY_LINT_NO_BOOL_FLAGS`), the offending `nodeName`, and a formatted `render()` message. Every diagnostic currently sets `isError = true`, causing `_ZorphySharedPartBuilder` to throw an `InvalidGenerationSourceError` before any Dart output file is written.
Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L40-L113), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L56-L62)

`ZORPHY_LINT_NO_BOOL_FLAGS` enforces the zero-preset archetype philosophy by rejecting boolean fields that model lifecycle states (`isLoading`, `hasError`, `isError`, etc.) or behavioral mode switches (`isRetry`, `silent`, `noCache`, or prefixes `force*`, `skip*`, `bypass*`) on `@ZorphyState`, `@ZorphyIntent`, and `@ZorphyUnion` hierarchies. When checking whether a node is in scope, `NoBoolFlagsLint` consults `node.isUnion` (since union variants lower to `ArchetypeKind.value`) and deduplicates visited nodes by `qualifiedName` so that identically named classes in different libraries are all inspected. Authors modeling a genuine domain boolean (such as `InteractiveUiNode.enabled` or `Product.inStock`) exempt the field by annotating either the abstract getter or the backing field with `@ZorphyDomainBool()`, which `HierarchyResolver._declaredFields` lowers into `ZorphyFieldIr.isDomainBool`.
Sources: [lints/no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L1-L141), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L353-L400), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L465-L487)

The table below details every diagnostic code emitted by the IR and hierarchy resolution layer:

| Diagnostic Code | Enum Member | Trigger Condition in Resolution | Resolution / Contract Guarantee |
| :--- | :--- | :--- | :--- |
| `ZORPHY_E001` | `e001MissingPrincipalKey` | An `@ZorphyEntity` root (`superTypes.isEmpty`) lacks `principalKey`, or the named field is missing, nullable, or neither `String` nor `int` | Ensures every entity root has a non-nullable `String` or `int` identity field |
| `ZORPHY_E002` | `e002MixedArchetypes` | A child node's `archetype` differs from a declared `superType.archetype`, or a union variant `implements` a conflicting second root | Prevents incompatible archetype mixing within a single sealed hierarchy |
| `ZORPHY_E003` | `e003DuplicateDiscriminator` | Two distinct nodes in the same hierarchy tree produce the same `snakeCaseName(cleanName)` `discriminatorValue` | Guarantees unambiguous wire tag resolution during polymorphic decoding |
| `ZORPHY_E004` | `e004FieldNotEncodable` | An `@ZorphyIntent` payload field's type is outside the canonical JSON allowlist (`bool`, `int`, `double`, `num`, `String`, `Object`, `dynamic`, `Map`, `List`, `Iterable`) | Prevents runtime exceptions in `toWire()` and `intentDigest` hashing |
| `ZORPHY_E005` | `e005DiscriminatorCollision` | An `@ZorphyIntent` payload field name matches the hierarchy's `discriminatorKey` | Prevents payload fields from overwriting the wire tag in `toWire()` |
| `ZORPHY_LINT_NO_BOOL_FLAGS` | `lintNoBoolFlags` | A non-exempt `bool` field on a `@ZorphyState`, `@ZorphyIntent`, or `@ZorphyUnion` node matches a lifecycle or behavioral flag name | Enforces closed polymorphic states/intents over boolean flag matrices |

Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L40-L73), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L594-L637), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L797-L905), [lints/no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L52-L91)

## Incremental Caching, Library Re-Rooting, and Plugin Abstraction

Because resolving a multi-library import closure invokes the Dart Analyzer, `_ZorphySharedPartBuilder` caches both parsed library declarations (`_libraryIrCache`, bounded at 512 entries) and resolved graphs (`_irCache`, bounded at 128 entries) keyed by a composite digest of the same-package closure (`path=digest|...`). Cache entries are treated as strictly read-only: when `_ZorphySharedPartBuilder.build` prepares the graph for a specific input library, it walks `ir.roots` to identify nodes whose `qualifiedName` starts with the input library's URI prefix (`libraryUri#`) and constructs a new `localIr` wrapper that re-roots at the topmost input-local nodes while retaining the full `ir.nodes` map for cross-library supertype field merging. For broader architectural context on how the import closure is constructed across packages, see [Cross-Library Hierarchies and Same-Package Import Closure Resolution](9-cross-library-hierarchies-and-same-package-import-closure-resolution), and for how `ArchetypeComposer` transforms `localIr` into Dart specs, see [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition).
Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L63-L108), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L167-L280)

Finally, third-party extensions interact with the resolved IR exclusively through `PluginContext.fromNode(ZorphyNodeIr node)`, which projects a `ZorphyNodeIr` into a minimal, read-only `PluginContext` containing `archetype`, `cleanName`, `principalKey`, `fields` (`List<PluginField>`), `isUnionRoot`, and `isUnionVariant`. By reconstructing `ZorphyArchetype.union` whenever `node.archetype == ArchetypeKind.value && node.isUnion` and stripping `$` prefixes via `concreteTypeName`, `PluginContext` prevents plugins from depending on internal analyzer elements or mutable IR structures. To explore how the build pipeline orchestrates element resolution prior to `HierarchyResolver`, proceed to [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts), or continue to [Extensible Emission via the Typed Plugin System](21-extensible-emission-via-the-typed-plugin-system).