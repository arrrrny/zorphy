The Zorphy v3 emission pipeline is closed by default: the [ArchetypeComposer](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts) walks a resolved `PolymorphicIr` and emits a fixed set of `code_builder` surfaces. The **typed plugin system** (issue #386, ZRP-013) opens that pipeline to third-party transforms without breaking its guarantees. A plugin inspects each node through an immutable, archetype-aware `PluginContext` and returns a transformed `code_builder` `Spec` through one of five typed hooks. Two invariants anchor the design: **an empty `PluginRegistry` is byte-identical to the composer with no plugin pipeline**, and **emission is 100% `code_builder`** — a plugin transforms `Spec` objects and never concatenates source text. Sources: [zorphy_plugin.dart](zorphy/lib/src/plugin/zorphy_plugin.dart#L1-L20)

## The Typed Hook Surface

`ZorphyPlugin` is an abstract, `const`-constructible base class whose every hook carries an **identity default**, so a subclass overrides only the surfaces it cares about and leaves the rest untouched. The five hooks partition the emitted surface into disjoint seams, each receiving the current `Class` spec plus the read-only `PluginContext` for the node being emitted.

| Hook | Owns | Default |
|------|------|---------|
| `transformClass` | Every emitted archetype class (entity / value / state / intent / union variant) | identity |
| `transformUnionRoot` | A sealed `@ZorphyUnion` root, applied **after** `transformClass` | identity |
| `transformPatch` | Every emitted `<Name>Patch` class | identity |
| `transformDescriptor` | Every emitted `_<Entity>Descriptor` class | identity |
| `extraLibraryDirectives` | Directives contributed to the generated library | `const <Directive>[]` |

The union root gets both `transformClass` and `transformUnionRoot`, in that order — a plugin that only cares about unions overrides `transformUnionRoot` and leaves `transformClass` alone. `extraLibraryDirectives` is the one non-`Class` hook: it returns `Directive` objects that the registry concatenates in plugin order, letting a plugin add imports or exports the generated library needs. Sources: [zorphy_plugin.dart](zorphy/lib/src/plugin/zorphy_plugin.dart#L30-L57)

## The Read-Only Plugin Context

A plugin never reaches into the analyzer element or the raw `ZorphyNodeIr`; it reads a typed, immutable snapshot instead, which keeps third-party transforms deterministic across all five archetypes. `PluginContext` exposes the archetype, the prefix-stripped `cleanName`, the inherited `principalKey` (or `null` outside an entity hierarchy), the node's own declared fields in declaration order, and the two union predicates `isUnionRoot` / `isUnionVariant`. Each field is surfaced as a `PluginField` carrying `name`, source-text `type`, and `isNullable`. Sources: [plugin_context.dart](zorphy/lib/src/plugin/plugin_context.dart#L37-L64)

The context is built from a resolved node through `PluginContext.fromNode`, which performs two non-trivial derivations. First, **union detection reads `ZorphyNodeIr.isUnion` as the only faithful signal**, because `@ZorphyUnion` lowers to the value archetype — without that flag a union and a plain value are indistinguishable. The archetype mapping therefore promotes a value node to `ZorphyArchetype.union` when `isUnion` is set. Second, the **root/variant split** is derived from the node's hierarchy position: `isUnionRoot` is `isUnion && isSealedRoot`, and `isUnionVariant` is `isUnion && !isSealedRoot`. Field types are normalized through `concreteTypeName` (which strips `$` prefixes) and nullability is read from `emitsQuestionMark`, so a plugin sees `String?` rather than the internal encoding. Sources: [plugin_context.dart](zorphy/lib/src/plugin/plugin_context.dart#L71-L95), [emission_name_helpers.dart](zorphy/lib/src/emission/emission_name_helpers.dart#L10-L10)

```mermaid
flowchart TD
    Node["Resolved ZorphyNodeIr"] -->|fromNode| Ctx["PluginContext (immutable)"]
    Ctx --> Arch["archetype: entity / value / union / state / intent"]
    Ctx --> Name["cleanName (prefixes stripped)"]
    Ctx --> PK["principalKey (entity only)"]
    Ctx --> Fields["List&lt;PluginField&gt; (name, type, isNullable)"]
    Ctx --> Pred["isUnionRoot / isUnionVariant"]
    Arch --> Hook["ZorphyPlugin hook receives (Class spec, PluginContext)"]
    Pred --> Hook
```

## Registry Fold Semantics

`PluginRegistry` is a `final class` holding an ordered `List<ZorphyPlugin>` and applying them as one pipeline. Each hook is a **left fold**: the registry seeds the result with the incoming spec and passes it through every plugin in order, so **plugin N sees the spec plugin N-1 produced**. This is what makes composition predictable — transforms stack rather than each receiving the original unchanged. `extraLibraryDirectives` differs by design: it concatenates every plugin's directives in registry order rather than folding a single value. Sources: [zorphy_plugin.dart](zorphy/lib/src/plugin/zorphy_plugin.dart#L65-L115)

The **identity guarantee** is the load-bearing acceptance criterion. Because every hook defaults to identity and an empty registry iterates zero plugins, `registry.isEmpty` is `true` and each fold returns its input spec verbatim. The TDD contract pins this by emitting both the raw spec and the registry-processed spec through `ZorphyEmitter.emitSpecs` and asserting byte-identical output for all four `Class` hooks, plus an empty directive list. Sources: [zorphy_plugin.dart](zorphy/lib/src/plugin/zorphy_plugin.dart#L59-L64), [v3_plugin_pipeline_test.dart](zorphy/test/plugin/v3_plugin_pipeline_test.dart#L183-L210)

```mermaid
flowchart LR
    Spec["Incoming Class spec"] --> P1["Plugin 1.transformClass"]
    P1 --> P2["Plugin 2.transformClass"]
    P2 --> P3["Plugin N.transformClass"]
    P3 --> Out["Emitted spec"]
    subgraph Empty["Empty registry"]
        E1["Incoming spec"] --> E2["(no plugins)"] --> E3["Byte-identical spec"]
    end
```

## Verification and Composition Guarantees

The test suite proves four properties beyond identity. A recording plugin tags each class it transforms with a marker method, letting the test assert the transform **reached the emitted output** through `emitSpecs`. Ordering is verified: `transformUnionRoot` runs strictly after `transformClass` for the same node. The **fold is proven real** by capturing the method names each plugin *received* — the first plugin sees a bare spec, the second sees the first's `pluginClass` marker, which a registry handing the original spec to every plugin would fail. Finally, `extraLibraryDirectives` accumulation is checked across two directive-contributing plugins. Sources: [v3_plugin_pipeline_test.dart](zorphy/test/plugin/v3_plugin_pipeline_test.dart#L88-L138), [v3_plugin_pipeline_test.dart](zorphy/test/plugin/v3_plugin_pipeline_test.dart#L212-L300)

The surface is exported as public API from the package root, so third-party plugins import `package:zorphy/zorphy.dart` and receive `PluginContext`, `PluginField`, `ZorphyPlugin`, `PluginRegistry`, and the re-exported `ZorphyArchetype`. **The `PluginRegistry` is not yet invoked during a `build_runner` build.** In `zorphy/lib`, `PluginRegistry` and the plugin hooks appear only in the plugin library and its public export — no builder, composer, or emitter code constructs a registry or calls its transforms. The cited tests build a `PluginRegistry` and call `emitSpecs` directly, proving the registry works in isolation, but they do not show that a `build_runner` build applies it. A third-party plugin registered through the documented API will leave generated output unchanged until the generator's emission is routed through `PluginRegistry`. Sources: [zorphy.dart](zorphy/lib/zorphy.dart#L31-L35), [v3_plugin_pipeline_test.dart](zorphy/test/plugin/v3_plugin_pipeline_test.dart#L1-L17)

## Where This Fits

The plugin system sits downstream of parsing and composition: it consumes the same `Class` specs the archetype emitters produce. To understand the specs a plugin transforms, read [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition) and [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts). The `PluginContext` fields map directly onto the resolved IR described in [The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution), and the union predicates depend on the lowering detailed in [Sealed Unions, Pattern Matching, and Sibling Morphing](14-sealed-unions-pattern-matching-and-sibling-morphing). For how the composer's emitted output is regenerated safely against existing source, continue to [AST-Based Smart Regeneration and Merge Orchestration](22-ast-based-smart-regeneration-and-merge-orchestration).