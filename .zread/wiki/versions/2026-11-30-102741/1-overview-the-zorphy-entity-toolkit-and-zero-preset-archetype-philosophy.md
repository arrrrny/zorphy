Welcome to **Zorphy**, a code-generation toolkit for Dart and Flutter that turns small, readable class declarations into fully featured, immutable data types. This page is your map of the whole system: what Zorphy *is*, the single design idea that shapes everything else — the **zero-preset archetype philosophy** — and where to go next depending on what you want to build. You do not need prior exposure to code generation to follow along; every term is introduced before it is used. By the end you will understand the five archetypes, the surface the generator produces for each, and how the pieces of the monorepo fit together.

Sources: [intro.mdx](website/src/content/docs/guides/intro.md#L1-L6), [README.md](README.md#L14-L16)

## What Zorphy Is — An Entity Toolkit, Not Just a JSON Generator

At its heart, Zorphy is a **code generator**: you write a short abstract class describing some fields, run `build_runner`, and Zorphy writes the concrete class for you — constructor, `==`, `hashCode`, `toString`, `copyWith`, and much more. What separates Zorphy from a plain "immutable data class" generator is that it treats your classes as **entities in a system**, not isolated DTOs. An entity has an identity, participates in hierarchies, crosses trust boundaries as wire data, gets partially updated through a patch algebra, and can be queried and mutated through reflection-free descriptors. The project describes itself precisely this way: a full **entity toolkit** with a nested patch system, a reflection-free descriptor, filter/query selectors, and an AI-agent CLI/MCP server, rather than only a `toJson`/`fromJson` factory.

Sources: [README.md](README.md#L16-L16), [README.md](README.md#L63-L67)

The practical consequence for a beginner is that the generator's output is **unconditional and rich**. Once you name a class as an archetype, you receive the whole toolkit surface for it — you never switch individual features on and off. The next section explains why that is the central design decision of Zorphy v3.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L1-L16), [zorphy_annotation.dart](zorphy_annotation/lib/zorphy_annotation.dart#L6-L14)

## The Zero-Preset Archetype Philosophy

The defining idea of Zorphy v3 is that a class is annotated with **exactly one of five archetypes**, and that archetype *names what the class IS*. There are no `preset:` selectors and no `generate*` boolean toggles to keep in sync — the failure mode where a feature flag drifts out of agreement with the class it decorates simply cannot occur, because the flags do not exist. Polymorphism, which older generators expressed through configuration, is instead **declarative**: you declare a `discriminator` field and list `explicitSubTypes`, and the generator resolves the rest. This is the "zero-preset" philosophy, and a dedicated release gate (`archetype_zero_toggle_gate_test.dart`) pins it so the toggles can never silently return.

Sources: [README.md](README.md#L37-L45), [AGENTS.md](AGENTS.md#L47-L50), [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L1-L7)

The reason this matters is best seen by contrast. In the previous v2 world, a single `@Zorphy(...)` annotation carried a `preset:` and a cluster of `generateJson`, `generateCompareTo`, and similar flags; the v3 migration removed that entire surface after a formal migration gate. What replaced it is a small, closed vocabulary of five archetypes whose *semantics* differ but whose *generated surface* is identical. The annotation library states the invariant directly: the archetypes "carry no codegen toggles: every archetype generates the same surface, and what varies is the semantics."

Sources: [zorphy/README.md](zorphy/README.md#L3-L17), [zorphy_annotation.dart](zorphy_annotation/lib/zorphy_annotation.dart#L29-L37)

## The Five Archetypes

Before the diagram and the tables that follow, you need the vocabulary. An **archetype** is one of five annotations you place on an abstract class; it tells the generator the *role* that class plays in your domain. The five are defined as a single closed set in the generator and mirrored as annotation classes in the annotation package.

| Archetype | Names what the class IS | Defining parameter | Typical use |
| --- | --- | --- | --- |
| `@ZorphyEntity` | An aggregate / event root with its own identity | `principalKey: #id` (required on the root, inherited by subtypes) | `User`, `Order`, `Product` |
| `@ZorphyValue` | An immutable value object with no identity | `discriminator` (default `'kind'`) | `Money`, `Address`, `Greeting` |
| `@ZorphyUnion` | A closed discriminated union of sibling variants | `discriminator` | `Result`, `AsyncStatus` |
| `@ZorphyState` | A (possibly sealed) state / view-model node | `discriminator` | `UiState`, `ProductUiState` |
| `@ZorphyIntent` | A replay-safe command / intent envelope | `replaySafe` (required, no default) | `AddToCartIntent` |

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L9-L100), [archetype.dart](zorphy/lib/src/archetype.dart#L1-L3)

Two of these deserve a beginner's attention because their required parameters encode a deliberate safety decision. `@ZorphyEntity` **requires** `principalKey` on the root — the generator refuses to emit an entity hierarchy whose identity field is missing, because an entity without identity is not an entity. `@ZorphyIntent` **requires** `replaySafe` with no default, forcing every command to make its replay-safety decision explicit; a leaf subtype may override it, but no intent can be declared without answering the question. These are not conveniences — they are the philosophy applied: the important decision is mandatory, not optional.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L18-L43), [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L67-L86)

The type-level half of this model lives in a set of **marker base interfaces**. Every generated class in an `@ZorphyEntity` hierarchy implements `ZorphyEntityBase<Id>` (where `Id` is the principal-key type), every union member implements `ZorphyUnionBase`, and so on, all sharing a common `ZorphyPolymorphicBase` super-marker. These interfaces carry no behavior; they exist so generic helpers — a patch, a lens, a codec — can constrain a type parameter to "any subtype of this archetype family" at compile time.

Sources: [archetype_bases.dart](zorphy_annotation/lib/src/archetype_bases.dart#L1-L36)

## What the Generator Produces — The Unconditional Surface

Because the archetype carries no toggles, the generated surface is the same shape for every archetype, and it is produced by a set of **emitters** that each own a disjoint slice of the output. The `ArchetypeComposer` is the conductor: it takes the resolved intermediate representation of your classes and asks each emitter for its part, then stitches the results into one library fragment. Understanding this division of labor is the key to reading the rest of the documentation, because each Deep Dive page zooms into exactly one of these emitters.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L1-L63)

The diagram below shows the pipeline from your declaration to the generated file. Read it left to right: you write an abstract `$`-prefixed class, `build_runner` invokes the shared-part builder, the parser lowers your class into the polymorphic IR, the composer fans that IR out to the emitters, and the emitters' output is written beside your source as a colocated part file. The prerequisite for reading it is just the archetype vocabulary above — each box is one stage you have already met.

```mermaid
flowchart LR
    A["You write<br/>@ZorphyEntity<br/>abstract class $User"] --> B["build_runner<br/>shared-part builder"]
    B --> C["Parser lowers to<br/>Polymorphic IR"]
    C --> D["ArchetypeComposer"]
    D --> E["Class emitter<br/>(shape, ==, copyWith)"]
    D --> F["Boundary codec<br/>(toWire / fromWire)"]
    D --> G["Patch emitter<br/>(diff / apply / compose)"]
    D --> H["Descriptor + Lenses<br/>(reflection-free)"]
    D --> I["Mock + WireFixtures<br/>(seed data)"]
    E --> J["user.zorphy.dart<br/>(colocated part)"]
    F --> J
    G --> J
    H --> J
    I --> J
```

Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L20-L56), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L103-L120)

The following table summarizes the generated members a beginner will actually touch, and which Deep Dive page documents each in full. Every archetype receives the class shape and the wire codecs. Every archetype **except** `@ZorphyIntent` receives the lens surface, and the descriptor surface applies to emitted entities. Only `@ZorphyEntity` additionally receives a patch class, and only `@ZorphyIntent` receives a canonical digest. `WireFixtures` is generated only for `@ZorphyEntity` and `@ZorphyIntent` — value, state, and union roots get no fixtures. The composer documents these precise per-archetype differences.

| Generated member | What it gives you | Archetypes | Deep Dive |
| --- | --- | --- | --- |
| Concrete class + `==` / `hashCode` / `toString` / `copyWith` | The immutable data type itself | All five | [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults) |
| `toWire` / `fromWire` + `ZorphyBoundaryResult` | Safe transport across a trust boundary | All five | [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult) |
| `<Name>Patch` (`diff` / `apply` / `compose` / `invert`) | Partial updates of deep graphs | Entity | [The Nested Patch Algebra](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync) |
| `Entity.descriptor` (`ZorphyEntityDescriptor<T>`) | Reflection-free field selectors and codecs | Entity | [Reflection-Free Entity Descriptors and Type-Safe Field Selectors](16-reflection-free-entity-descriptors-and-type-safe-field-selectors) |
| `<Name>Lenses` + `resolvePath` | Typed, composable accessors | All non-intent | [Typed Lenses and JSON Pointer Path Resolution](17-typed-lenses-and-json-pointer-path-resolution) |
| `intentDigest()` | Canonical, replay-safe command identity | Intent | [Replay-Safe Intents and Canonical Intent Digests](15-replay-safe-intents-and-canonical-intent-digests) |
| `<Name>MockData` | Deterministic seed data | All five | [Mock Data Seeding and Compile-Time Diagnostic Gates](18-mock-data-seeding-and-compile-time-diagnostic-gates) |
| `<Name>WireFixtures` | Corrupt-map and round-trip test fixtures | Entity, Intent | [Mock Data Seeding and Compile-Time Diagnostic Gates](18-mock-data-seeding-and-compile-time-diagnostic-gates) |

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L12-L57), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L1-L52)

## The Toolkit Capabilities at a Glance

The generated members are not independent utilities; they form a small, coherent **algebra** that composes. A patch can be diffed between two values, applied to a third, composed with another patch, and inverted to undo itself; the same patch reports which JSON-pointer paths it changed so a three-way sync can detect conflicts. A lens reads and writes one field and composes with another lens to reach a nested leaf. A boundary result decodes untrusted wire data without ever leaking a raw `TypeError`. The table below names each capability and the single contract that makes it trustworthy — this is the "why it fits together" view.

| Capability | The contract it honors | Where it lives |
| --- | --- | --- |
| Patch algebra | Identity, associativity, left-to-right composition, invert round-trip, empty-is-noop | `ZorphyPatch<T>` |
| Nested patches | A nested field carries its sub-entity's own patch, so deep edits compose | `PatchBase` / `PatchNested` |
| Wire codecs | Untrusted decode returns `BoundaryOk` or `BoundaryErr`, never a raw cast error | `ZorphyBoundaryResult<T>` |
| Schema evolution | `tolerant` ignores unknown keys; `strict` rejects them as `unknown_field` | `ZorphyWireMode` |
| Lenses | put-get, get-put, put-put laws; paths concatenate on composition | `ZorphyLens<S, V>` |
| Intent identity | SHA-256 over canonical JSON of the intent name + field values | `ZorphyIntentDigest` |
| Reflection-free descriptor | A generic seam over `fromWire` and `diff`, valid under Dart AOT | `ZorphyEntityDescriptor<T>` |

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L27-L101), [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L1-L70), [boundary.dart](zorphy_annotation/lib/src/boundary.dart#L1-L57), [zorphy_wire_mode.dart](zorphy_annotation/lib/src/zorphy_wire_mode.dart#L1-L25), [lens.dart](zorphy_annotation/lib/src/lens.dart#L1-L24), [intent.dart](zorphy_annotation/lib/src/intent.dart#L1-L43), [zorphy_entity_descriptor.dart](zorphy_annotation/lib/src/zorphy_entity_descriptor.dart#L6-L26)

A compile-time philosophy backs all of this. Zorphy treats certain shapes as *mistakes to be caught at generation time*, not runtime surprises. The clearest example is `ZORPHY_LINT_NO_BOOL_FLAGS`: a behavioral or lifecycle boolean (`isLoading`, `hasError`, `forceRefresh`) on a state, intent, or union variant is rejected during the build with a message naming the field and its replacement, because such a flag is exactly the ambiguity the archetypes exist to delete. A genuine domain boolean (`Product.inStock`) opts out with `@ZorphyDomainBool()`. This "fail the build, not the runtime" posture recurs throughout the toolkit.

Sources: [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L1-L45), [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L102-L134)

## How the Monorepo Fits Together

Zorphy ships as **three version-locked packages** plus a documentation site, and the boundaries between them are strict. The annotation package is what your code imports; the generator package is the `dev_dependency` that runs at build time; the migrator is a standalone codemod for legacy sources. The generator is forbidden from using `StringBuffer` in emission paths — every declaration is built as a `code_builder` spec — and the three packages always publish at the exact same version. The tree below is the shape you will navigate as you move through the documentation.

```text
zorphy/ (monorepo)
├── zorphy_annotation/    # What you import: the 5 archetypes, Patch, Lens,
│                         #   ZorphyBoundaryResult, ZorphyEntityDescriptor, Field
├── zorphy/               # The generator (dev_dependency): parser → IR →
│                         #   composer → emitters, plus CLI + MCP server
├── zorphy_migrator/      # Standalone codemod for legacy freezed / @Zorphy2
└── website/              # This documentation site
```

Sources: [AGENTS.md](AGENTS.md#L64-L75), [zorphy.dart](zorphy/lib/zorphy.dart#L1-L36)

The generator's own source tree reveals the pipeline stages you saw in the diagram, and it is worth internalizing the directory names because the Deep Dive pages are organized around them: `parser/` lowers declarations into the polymorphic IR, `emission/` holds the composer and the individual emitters, `merge/` powers smart regeneration, `migration/` holds the v2→v3 codemod, `plugin/` exposes the typed extension surface, and `cli/` plus `mcp/` provide the agent-facing tooling.

Sources: [zorphy/lib/src](zorphy/lib/src), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L1-L18)

## AI-Friendly Tooling

Zorphy is designed to be driven by AI agents as much as by humans. Two front doors lead to the same generator: a **command-line interface** (`zorphy create`, `zorphy build`, `zorphy list`) and a **Model Context Protocol (MCP) server** that exposes the same operations as tools an agent can call. Both scaffold archetype classes for you, so an agent can create, extend, and build entities without hand-writing the abstract declarations. The CLI and MCP server are documented as first-class surfaces precisely because "scaffold and manage entities from an agent or the command line" is a stated feature, not an afterthought.

Sources: [README.md](README.md#L59-L60), [zorphy/README.md](zorphy/README.md#L68-L92), [AGENT_QUICK_START.md](AGENT_QUICK_START.md#L18-L62)

Extensibility is also typed and safe. A third-party **plugin** inspects each node through a typed `PluginContext` and transforms the emitted `code_builder` specs through hooks like `transformClass` and `transformPatch`; every hook defaults to the identity, so an empty plugin registry produces byte-identical output to having no plugin pipeline at all. This means the toolkit can grow without forking the generator, while keeping the "100% code_builder, zero StringBuffer" guarantee intact.

Sources: [zorphy_plugin.dart](zorphy/lib/src/plugin/zorphy_plugin.dart#L1-L57), [AGENTS.md](AGENTS.md#L81-L82)

## Where to Go Next

The catalog is sequenced so each page builds on the last. If you are brand new, install the packages and generate your first class next; then learn to choose the right archetype before going deep. The suggested progression through **Get Started** is:

1. [Quick Start: Installing Zorphy and Generating Your First Archetype Class](2-quick-start-installing-zorphy-and-generating-your-first-archetype-class) — install the dependencies and run your first build.
2. [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent) — pick the right archetype for each class.
3. [Scaffolding with the Zorphy CLI and AI Agent MCP Server](4-scaffolding-with-the-zorphy-cli-and-ai-agent-mcp-server) — generate classes from the command line or an agent.
4. [Migrating from Freezed and Upgrading from Zorphy v2 to v3](5-migrating-from-freezed-and-upgrading-from-zorphy-v2-to-v3) — bring an existing codebase across.

When you are ready to understand *how* the generator works rather than just how to use it, continue into **Deep Dive**, starting with [Monorepo Topology and Package Boundaries](6-monorepo-topology-and-package-boundaries) and [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts). Each generated member listed in the tables above has a dedicated page, so you can jump straight to the capability you need — for example, the [Nested Patch Algebra](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync) or [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult).