A Zorphy **union** is a closed set of value variants declared under one `@ZorphyUnion` root, and the v3 pipeline turns that declaration into three cooperating generated surfaces: a **sealed class hierarchy** that the Dart 3 type system enforces as closed, an **exhaustive pattern-matching extension** (`when` / `maybeWhen`) mounted on the root, and a family of **sibling-morphing extensions** (`changeTo<Sibling>`) that move an instance between variants without restating shared fields. This page explains how those surfaces are derived from a single intermediate representation, why the matcher is exhaustive *by construction* rather than by convention, and the fail-closed rules that withhold a matcher arm or a morph method whenever the emitted body could not compile. The scope is the union contract introduced by issue #231 and lowered through the polymorphic IR; the class-shape mechanics shared with entities live in [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults), and the wire codec that a union also receives is covered by [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult).

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L59-L65), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L1-L16), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L25-L30)

## One Declaration, One IR: How a Union Lowers

The foundational design decision is that `@ZorphyUnion` has **no representation of its own** in the intermediate representation. The annotation is a thin marker carrying only a wire `discriminator` (defaulting to `'kind'`), and it deliberately lowers to `ArchetypeKind.value` — a union is modeled as a closed set of value variants with no principal key. What distinguishes a union from a plain `@ZorphyValue` downstream is a single boolean on the node, `ZorphyNodeIr.isUnion`, which every emitter reads instead of branching on the original annotation. This means the class emitter, the matcher, the morphing emitter, and the codec all consume **one structure**, and the resolver's acceptance criterion — that the factory form and the `implements` form produce identical IR — is a structural property rather than a special case.

The resolver performs the lowering in two phases. First it collects declarations; when it meets a union root it walks the redirecting factory variants (`factory $AsyncStatus.loading() = $Loading;`) and registers each variant as a **synthetic concrete leaf** of the union's hierarchy, even when the variant class carries no archetype annotation of its own. A variant that *does* carry `@ZorphyValue` is registered normally but still stamped `isSyntheticLeaf` and `isUnion` through membership in the variant set. The graph edges are then resolved by a nearest-annotated-supertype rule, so `implements $AsyncStatus` is what wires a leaf to its root.

```mermaid
flowchart TD
    A["@ZorphyUnion abstract class $AsyncStatus"] -->|"lowers to"| B["ArchetypeKind.value + isUnion=true"]
    A -->|"redirecting factories"| C["synthetic concrete leaves"]
    D["@ZorphyValue class $Loading implements $AsyncStatus"] -->|"nearest annotated supertype"| B
    B --> E["PolymorphicIr: one sealed root, N leaves"]
    C --> E
    E --> F["PolymorphicClassEmitter → sealed/final classes"]
    E --> G["PolymorphicMatcherEmitter → when / maybeWhen"]
    E --> H["PolymorphicMorphingEmitter → changeTo"]
```

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L59-L65), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L404-L413), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L63-L99)

## The Sealed Class Shape

The class emitter renders the hierarchy as Dart 3 sealed classes, and the modifier assignment is where "closed union" becomes a compiler-enforced fact. Every **root and intermediate** node is emitted `sealed`, which forbids any subtype outside the shared part library — exactly the closed set the archetype describes. Every **concrete leaf** is emitted `final`, extends its *nearest* sealed ancestor (never the root when an intermediate sits between them), and implements the archetype base marker. For a union that marker is `ZorphyUnionBase`, not `ZorphyValueBase`, so a consumer bounding a type parameter `T extends ZorphyUnionBase` accepts a variant while a plain value does not — a distinction the emitter derives purely from the `isUnion` flag on an `ArchetypeKind.value` node.

Type parameters flow through unchanged, bounds included, which is what makes generic unions compile: `sealed class AsyncSlice<T>` with `final class SliceData<T> extends AsyncSlice<T>`. A leaf redeclares its inherited fields as `@override final`, and the union **root** additionally re-emits its redirecting variant factories and forwards user-declared statics, so the generated root preserves the author's construction surface (`const AsyncStatus.loading(...)`, dot-shorthand `.loading(...)`) rather than only exposing `fromTrusted`.

| Modifier | Applied to | Effect |
|----------|-----------|--------|
| `sealed` | root + abstract intermediates | No subtype outside the library; enables exhaustive switch |
| `final` | concrete leaves | Cannot be extended further; the matchable terminal set |
| `implements ZorphyUnionBase` | every union node | Consumer bound `T extends ZorphyUnionBase` accepts variants |
| `extends <nearest sealed ancestor>` | leaf + intermediate | Immediate-neighbour superclass per Dart 3 rules |

Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L421-L455), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L605-L621), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L511-L519)

## Exhaustive Pattern Matching: `when` and `maybeWhen`

Pattern matching is delivered as an **extension on the root** named `<Root>WhenE`, because the root is the only node that knows the whole closed variant set. The extension declares two methods. `when<T>` takes one **required** callback per concrete variant and returns a `switch (this)` expression whose arms are the variants in declaration order; `maybeWhen<T>` takes **optional** callbacks plus a required `orElse` and is emitted as guarded `if (self is Variant)` branches rather than a switch, because optional callbacks have no exhaustive set to match.

The exhaustiveness guarantee is *structural*, not aspirational. The switch is exhaustive because the root is `sealed`, every variant is a `final` class in the same library, and the emitter produces one arm per concrete variant it actually emitted. The matcher walks the hierarchy depth-first, collecting an `_Arm` (class name, use-site type, lower-camel callback name) for each concrete leaf — and it uses the *same* `emittableLeaves` / `isEmittableChild` predicates the class emitter uses, so the two can never disagree about what was emitted. If any variant was pruned, the whole matcher is **withheld** rather than emitted non-exhaustive; a partial `when` would surface as `non_exhaustive_switch_expression` in the consumer, so the emitter fails closed.

Two subtleties make the generated matcher robust. Generic variants are armed with the **root's** type parameters (`Left<U>` under `Root<T>` arms as `Left<T>`), because the root's parameters are the only ones in scope inside the extension. And a **reserved-identifier policy** protects the generated bodies: a variant named `Value` or `OrElse` would otherwise collide with the per-arm `value` binding or the `orElse` parameter, so the callback is renamed (`value2`, `orElse2`) and the result type parameter falls through `T → TResult → TValue → TOut → TResult2` rather than shadowing a hierarchy parameter.

```mermaid
flowchart LR
    A["const Loading()"] -->|"when<T>({loading, ready})"| B["switch (this)"]
    B --> C["Loading value => loading(value)"]
    B --> D["Ready value => ready(value)"]
    E["maybeWhen<T>({ready, orElse})"] --> F["if (self is Ready) ... else orElse()"]
```

Sources: [polymorphic_matcher_emitter.dart](zorphy/lib/src/emission/polymorphic_matcher_emitter.dart#L1-L49), [polymorphic_matcher_emitter.dart](zorphy/lib/src/emission/polymorphic_matcher_emitter.dart#L150-L208), [polymorphic_matcher_emitter.dart](zorphy/lib/src/emission/polymorphic_matcher_emitter.dart#L271-L329), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L272-L287)

## Sibling Morphing: `changeTo<Sibling>` and Reference Preservation

Sibling morphing answers a different question from matching: given an instance of one concrete variant, how do you obtain an instance of a *sibling* variant without restating the fields they share? The morphing emitter produces one extension per concrete source (`<Source>Morphing`) carrying one `changeTo<Target>` method per *other* concrete leaf, so both directions get their own method. The body always constructs the target through `fromTrusted`, never an unnamed constructor, keeping every body uniform whether or not the target has fields.

The field-classification rule is the heart of the contract, and it is what makes morphing safe. For each target field the emitter looks up the source's field of the same name and compares **bare types** (dollar-prefixes lowered, trailing `?` dropped):

- **Shared and non-nullable on both sides** → copied off the receiver verbatim (`name: name`). This is the **reference-preservation path**: a `DateTime` or an entity `principalKey` survives the morph with `identical` intact, because the argument resolves to `this.name` and is never cloned. **Collections are the exception**: a collection field is defensively snapshotted by the target's `fromTrusted` constructor, so the target collection has equal contents but a **different identity** — do not rely on collection identity across a morph.
- **Shared but nullable on the target** → an optional override parameter falling back to `name ?? this.name`, so an unset override keeps the receiver's value.
- **Target-owned, or shared by name but typed differently** (a covariant sibling pair) → a required (or optional-if-nullable) parameter the caller supplies as the target declares it. A field shared by name but *not* by type is explicitly **not** shared.

Generics ride along positionally: the extension declares the source's type parameters, and the target constructor binds them to the source's names, so `SliceData<T>.changeToSliceLoading()` returns `SliceLoading<T>`. The morph is emitted **unconditionally** for every hierarchy with at least two emittable leaves (an entity hierarchy morphs too, not only unions), and it is independent of any legacy JSON round-trip generator, so the two can never collide on one class.

| Field relationship | Emitted parameter | Body argument | Reference |
|--------------------|-------------------|---------------|-----------|
| Shared, non-nullable both sides | none | `name: name` | preserved (`identical`) — except collections, which are snapshotted (equal contents, different identity) |
| Shared, nullable on target | optional override | `name: name ?? this.name` | receiver's value if unset |
| Target-owned | required (or optional if nullable) | `name: name` | caller-supplied |
| Shared name, different type | required, target's type | `name: name` | caller-supplied |

Sources: [polymorphic_morphing_emitter.dart](zorphy/lib/src/emission/polymorphic_morphing_emitter.dart#L1-L43), [polymorphic_morphing_emitter.dart](zorphy/lib/src/emission/polymorphic_morphing_emitter.dart#L124-L219), [polymorphic_morphing_emitter.dart](zorphy/lib/src/emission/polymorphic_morphing_emitter.dart#L229-L263)

## Fail-Closed Posture: When Arms and Morphs Are Withheld

Both the matcher and the morphing emitter share a single philosophy: **never emit a body that cannot compile**. Because the emission pipeline is text-based and has no type system, every generic interaction is checked conservatively, and the safe response to an unverifiable case is to withhold the surface entirely rather than emit broken code. This keeps the "zero analyzer diagnostics" property that the tests assert as the real acceptance gate.

Three refusals govern the matcher's arms, all fail-closed: a variant the class emitter pruned would leave the switch non-exhaustive; a variant whose type-parameter **arity** differs from the root's binds nothing positionally; and a variant whose declared **bound** the root's bound does not satisfy (`Narrow<T extends int>` under `Root<T extends num>`) cannot be armed without `type_argument_not_matching_bounds`. The morphing emitter applies the mirror logic: it withholds a `changeTo` method when the target's arity differs from the source's, or when a target bound is not satisfied by the corresponding source bound, and it withholds the whole method if any target field would be left without an argument.

| Condition | Matcher | Morphing |
|-----------|---------|----------|
| Variant pruned by class emitter | whole matcher withheld | — |
| Arity mismatch (generic) | arm refused → matcher withheld | method withheld |
| Bound not satisfied (tighter variant) | arm refused → matcher withheld | inbound method withheld |
| Target field unreachable by any argument | — | method withheld |
| Name collision (`Value`, `OrElse`) | callback renamed, still emitted | n/a |

The runtime tests confirm the reference-preservation acceptance gate directly: a shared `DateTime` survives a morph with `identical(...) == true`, while a collection field is defensively snapshotted at construction (so `identical` is `false` but contents are equal) — the morph carries the value, never the caller's mutable reference.

Sources: [polymorphic_matcher_emitter.dart](zorphy/lib/src/emission/polymorphic_matcher_emitter.dart#L128-L149), [polymorphic_morphing_emitter.dart](zorphy/lib/src/emission/polymorphic_morphing_emitter.dart#L130-L153), [issue_231_v3_matchers_morphing_test.dart](zorphy/test/generation/issue_231_v3_matchers_morphing_test.dart#L517-L557), [v3_union_runtime_test.dart](zorphy/example/test/v3_union_runtime_test.dart#L98-L129)

## Composition: How the Surfaces Reach the Shared Part

The three surfaces are wired together by the `ArchetypeComposer`, which walks each resolved root and appends the matcher fragment (for union roots, since the matcher self-checks `root.isUnion`) and the morphing fragment (for every non-intent root). Both are **unconditional** — no `generate*` toggle gates them in the v3 pipeline, so a consumer that composes a union at all gets the matcher and morphing by default. The class shape, codec, matchers, and morphing all read the same `PolymorphicIr`, which is why a change to what counts as an "emittable leaf" propagates consistently across every surface.

The end-to-end tests pin the exact generated strings — `extension AsyncStatusWhenE on AsyncStatus`, `Loading changeToLoading()`, `SliceData<T> value => sliceData(value)`, `return DoneTask.fromTrusted(result: result, id: id, ...)` — and then re-analyze the composed part with the analyzer to prove it produces zero diagnostics. That analyzer-clean assertion is what upgrades "the switch is exhaustive" and "the morph body type-checks" from string-shaped hopes into verified properties.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L418-L434), [issue_231_v3_union_e2e_test.dart](zorphy/test/generation/issue_231_v3_union_e2e_test.dart#L23-L65), [issue_231_v3_matchers_morphing_test.dart](zorphy/test/generation/issue_231_v3_matchers_morphing_test.dart#L347-L381)

## Where to Go Next

Having seen how unions lower to one IR and fan out into sealed classes, exhaustive matchers, and reference-preserving morphs, continue with the surfaces that reuse the same intermediate representation. [Replay-Safe Intents and Canonical Intent Digests](15-replay-safe-intents-and-canonical-intent-digests) covers the one archetype the composer treats specially (intents emit their own classes and `toWire`). [Reflection-Free Entity Descriptors and Type-Safe Field Selectors](16-reflection-free-entity-descriptors-and-type-safe-field-selectors) and [Typed Lenses and JSON Pointer Path Resolution](17-typed-lenses-and-json-pointer-path-resolution) show the per-node surfaces the composer splices into every non-intent class alongside the union contract. For the wire behavior a union inherits as an `ArchetypeKind.value` hierarchy, see [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult), and for the shared class-shape mechanics (copyWith, sentinel defaults) that every leaf receives, see [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults).