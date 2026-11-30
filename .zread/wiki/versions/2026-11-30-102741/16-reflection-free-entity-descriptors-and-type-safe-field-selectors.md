Dart AOT has no `dart:mirrors`. That single constraint decides the shape of Zorphy's entire runtime-introspection story: a generic container cannot ask a type what its identity field is, cannot enumerate its payload, cannot diff two instances. Zorphy's answer is to **move the reflection into the generator** and hand the runtime a `static const` object instead — `ZorphyEntityDescriptor<T>` for whole-entity seams, `<Entity>Fields` / `ZorphyField<T, V>` for typed per-field selectors. This page documents both surfaces: what the generator emits, which members are intrinsic versus derived, how hierarchy roots and leaves change the contract, and where the type system deliberately widens to `Object?` in order to stay heterogeneous.

Sources: [zorphy_entity_descriptor.dart](zorphy_annotation/lib/src/zorphy_entity_descriptor.dart#L1-L25), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L1-L29)

## The AOT Constraint and the Two-Seam Answer

The problem statement is narrow and worth restating exactly, because it eliminates the obvious designs. A generic algorithm written as `T extends ZorphyEntityBase` knows nothing about `T` at runtime: no field list, no principal key, no patch type, no codec. A `runtimeType` switch is the usual Dart workaround and is unavailable here — it is not merely slow, it is un-writable for an open set of entity types, and any reflective field lookup requires `dart:mirrors`, which does not exist under `dart compile exe`. Zorphy therefore emits, for every eligible `@ZorphyEntity`, a `static const <Entity>descriptor = _<Entity>Descriptor();` spliced into the generated class plus a top-level `final class _<Entity>Descriptor implements ZorphyEntityDescriptor<<Entity>>`. The descriptor closes over the two things that were already static on generated types — `fromWire` on the entity and `diff` on `<Entity>Patch` — so a caller holding only the interface can round-trip a value whose concrete type it never names.

```mermaid
graph TD
    A["@ZorphyEntity(principalKey: #id)<br/>abstract class $Product"] --> B["Hierarchy Resolver<br/>PolymorphicIr"]
    B --> C["EntityDescriptorGenerator"]
    B --> D["EntityFieldsGenerator"]
    C --> E["static const Product.descriptor<br/>= _ProductDescriptor._()"]
    C --> F["final class _ProductDescriptor<br/>implements ZorphyEntityDescriptor<Product>"]
    D --> G["abstract final class ProductFields<br/>static const ZorphyField per field"]
    E --> H["Generic algorithm<br/>&lt;T extends ZorphyEntityBase&gt;"]
    G --> I["Typed query / sort / lens<br/>ProductFields.price.lessThan(100)"]
    F --> J["Product.fromWire<br/>ProductPatch.diff"]
```

The reflection ban is not a convention; it is a test. A structural guard scans the generator library for a real `import 'dart:mirrors'` directive (doc comments that merely mention mirrors are explicitly tolerated, since the emitters reference the absence in prose) and fails the release gate on a hit. The same suite notes that the JSON-Pointer lens and the entity descriptor are the two surfaces that resolve fields without mirrors, which is why the generated output is AOT-safe by construction rather than by measurement.

Sources: [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L30-L81), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L239-L249), [deterministic_structural_guards_test.dart](zorphy/test/audit/deterministic_structural_guards_test.dart#L1-L27), [deterministic_structural_guards_test.dart](zorphy/test/audit/deterministic_structural_guards_test.dart#L177-L205)

## Two Descriptor Families, Not One

The single most common source of confusion is that "the descriptor" names two distinct generated artifacts with different variance, different membership rules, and different jobs. They are complementary, not redundant.

| Dimension | `ZorphyEntityDescriptor<T>` | `<Entity>Fields` / `ZorphyField<T, V>` |
|---|---|---|
| Emitted member | `static const <Entity>descriptor` on the class | top-level `abstract final class <Entity>Fields` |
| Field representation | `Field<T, Object?>` — widened | `ZorphyField<T, V>` — value type preserved |
| Eligible nodes | entity **roots** only (non-generic, with a principal key) | every concrete non-generic entity **or value** leaf |
| Carries | `diff`, `applyPatch`, `toWire`, `fromWire`, conflict sets | `name` / `jsonKey` / `pointer` / `get` / `set`, predicates |
| Consumer | a generic container that must not name the type | application code building filters, sorts, lenses |
| Issue | #251 / ZRP-003 | #247, write bridge hardened in #301 |

The descriptor interface is deliberately heterogeneous: `TValue` on the field accessors is `Object?`, because one entity carries fields of many types and a single descriptor slot cannot be typed per field. The generated `_<Entity>Descriptor` supplies the typed extractor closures that the widened slot cannot express. `ZorphyField` takes the opposite trade: it is invariant in `V` (its `set` is a function-typed field), so it stays precisely typed and is the surface you want for `ProductFields.price.lessThan(1000.0)`.

Sources: [zorphy_entity_descriptor.dart](zorphy_annotation/lib/src/zorphy_entity_descriptor.dart#L22-L73), [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L1-L64), [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L19-L44)

## Anatomy of the Generated Descriptor

The interface declares twelve members; the emitter distinguishes those that need the concrete type from those that are pure derivation. Seven are emitted per node — `typeName`, `principalKeyField`, `fields`, `diff`, `applyPatch`, `toWire`, `fromWire` — and the remainder (`principalKeyOf`, `fieldByPath`, `conflictingPaths`, `composePatches`) are computed from those. The emitted bodies are worth reading literally, because each one is a one-line delegation to a surface the composer already produces:

```dart
final class _ProductDescriptor implements ZorphyEntityDescriptor<Product> {
  const _ProductDescriptor._();

  String get typeName => 'Product';
  Field<Product, Object?> get principalKeyField =>
      Field<Product, Object?>(
        'id',
        (entity) => entity.id,
        (entity, value) => entity.copyWith(id: value as String),
      );
  List<Field<Product, Object?>> get fields => [ /* … */ ];
  ZorphyPatch<Product> diff(Product previous, Product next) =>
      ProductPatch.diff(previous, next);
  Product applyPatch(Product entity, ZorphyPatch<Product> patch) =>
      patch.apply(entity);
  Map<String, Object?> toWire(Product entity) => entity.toWire();
  ZorphyBoundaryResult<Product> fromWire(Map<String, Object?> raw) =>
      Product.fromWire(raw);
  // …principalKeyOf, fieldByPath, conflictingPaths, composePatches
}
```

Two derived bodies encode real semantics rather than boilerplate. `conflictingPaths` intersects the two patches' wire keys and renders the result as JSON pointers — `{'/$key'}` — which makes the three-way conflict set reflection-free and identical for every entity, since the changed top-level fields *are* the wire keys. `fieldByPath` strips a leading `/` and linearly scans `fields`, so both `'/name'` and `'name'` resolve and an unknown name returns `null` rather than throwing.

One drift is worth flagging for anyone reading the emitter's prose: the library doc states that `principalKeyOf`, `fieldByPath`, `conflictingPaths` and `composePatches` have "reflection-free DEFAULT implementations over those, so the generated class stays minimal", but `_buildDescriptorClass` in fact emits a concrete body for all four. The contract therefore lives in the generator, not in a Dart `mixin` default — behaviourally identical, structurally different from the documented intent.

Sources: [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L23-L28), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L217-L285), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L361-L445), [zorphy_entity_descriptor.dart](zorphy_annotation/lib/src/zorphy_entity_descriptor.dart#L54-L72)

## The Write Bridge and the Invariance Problem

A descriptor field is not read-only. `Field<TEntity, TValue>` carries an optional `setValue` closure, and the generated descriptor populates it for **every** field plus the principal key: the value arrives widened to `Object?`, the closure casts it to the field's real declared type, and rebuilds through `copyWith`. A correctly typed value writes through; a mistyped one raises `TypeError` — exactly the contract `copyWith` and `ZorphyField.set` already have. The cast target is derived from the IR field's declared type with nullability spelled out, which is why `_DescriptorField` stores `type` alongside `name`.

The identical problem appears in the typed family and is solved differently. Because `ZorphyField<T, V>` has a function-typed `set`, it is **invariant** in `V`: a `ZorphyField<T, String>` is not a `ZorphyField<T, Object?>`, and Dart only reports that when `.set` is first read — a late, confusing failure. `asObject` returns a *new* descriptor whose `set` accepts any value and performs `value as V` itself. The generated `<Entity>Fields.all` registry is consequently `final`, not `const`, and is built from `List.unmodifiable([price.asObject, …])`: only an erased entry can be written through from an `Object?`-typed slot, while the unmodifiable list stops a caller from removing an entry and breaking later `byPointer` lookups.

Sources: [query/field.dart](zorphy_annotation/lib/src/query/field.dart#L1-L21), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L225-L236), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L450-L459), [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L46-L67), [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L148-L169)

## Emittability: Why Only Roots Get a Descriptor

The eligibility predicate is four conjuncts — `archetype == entity`, no type parameters, no supertypes, non-null `principalKey` — and each exclusion is a type-checking consequence rather than a policy choice:

- A hierarchy **leaf**'s patch is `<Leaf>Patch extends <Root>Patch`, hence a `ZorphyPatch<Root>`, not a `ZorphyPatch<Leaf>`. A leaf descriptor could not return one from `diff`.
- An abstract **intermediate**'s patch is a typedef with no reachable static `diff`.
- A **generic** container is parameterised by the root type it stores anyway.
- An **intent** carries no patch at all.

The principal key itself is validated earlier, at resolve time, under `ZORPHY_E001`: the named field must exist on the class, be non-nullable, and be `String` or `int`. A missing or malformed key is a build diagnostic, never a runtime surprise in `principalKeyOf`.

Name collisions are resolved by a rename ladder rather than by dropping the surface: the static field is `descriptor`, then `entityDescriptor`, then `$$descriptor`, and only a node whose model occupies all three loses the registry. The `<Entity>Fields` registry applies the same rule to `all` → `allFields` → `$$all`, and its private tear-off helpers (`_getPrice` / `_setPrice`) are uniqued against every member name already taken, `title` versus `Title` included.

Sources: [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L83-L137), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L612-L640), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L778-L790), [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L81-L108), [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L220-L229)

## Hierarchy Roots: Diff Dispatch and Rebuild Dispatch

A sealed root is where the descriptor's contract becomes subtle, and the emitter handles two distinct hazards.

The first is `diff`. A standalone entity's `<Entity>Patch.diff` compares every field, so plain delegation is correct. A root's patch compares only the **shared** fields, because that patch must apply to any subtype while leaving leaf-only fields intact — so `applyPatch(previous, diff(previous, next))` can silently differ from `next` when the change is confined to a leaf-only field. The generated body therefore dispatches on the runtime subtype when both values are the same concrete leaf, delegating to that leaf's own patch, which covers the whole payload. When the two values are different leaves, it throws `ArgumentError` — a patch rebuilds its target through that target's `copyWith` and can never change the runtime subtype, so returning a patch would be a lie.

The second is `_rebuild`, the write path. A concrete leaf writes through its own `copyWith`; a root has none, so the write becomes a Dart 3 `switch` over the concrete leaves below it, each arm calling `_node.copyWith(field: value as T)`. This mirrors what the JSON-Pointer emitter does for `resolvePath`, and it is why the descriptor's field writes work uniformly across a hierarchy.

```mermaid
graph LR
    A["descriptor.diff(a, b)"] --> B{"any concrete leaf<br/>below root?"}
    B -- "no" --> C["RootPatch.diff(a, b)<br/>shared fields only"]
    B -- "yes" --> D{"a is L && b is L<br/>for one leaf L?"}
    D -- "yes" --> E["LPatch.diff(a, b)<br/>whole payload"]
    D -- "no" --> F["ArgumentError<br/>subtype change unrepresentable"]
```

Sources: [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L139-L197), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L199-L215), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L1-L28)

## Composition Order in the Library Fragment

Emission order is a correctness requirement, not aesthetics: the `descriptor` static references `_<Entity>Descriptor`, so the class must be appended after the entities that own the field. The composer computes the descriptor maps once per library from the **top-level** IR — a node's visible payload walks its ancestors, so the emitter needs the whole graph, not the subtree — splices the static field through `PolymorphicClassEmitter`'s `extraFields` hook alongside the lens registry, and appends the descriptor classes as a final fragment. Visible-field computation is own-fields-first-then-ancestors with first-declaration-wins, so a covariant redeclaration keeps the leaf's narrowed type and every emitted extractor names a real getter.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L277-L323), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L399-L405), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L100-L121)

## Typed Selectors and the Query Layer

`ZorphyField<T, V>` is where the descriptor stops being infrastructure and becomes an authoring surface. Each constant carries `name`, `jsonKey` (in v3 the wire key *is* the field name), an RFC 6901 `pointer`, and the `get`/`set` pair; from there the instance methods build the algebra: `equals` / `notEquals` / `isIn` / `isNull` / `isNotNull` / `nested` produce `ZorphyFilter<T>`, `asc` / `desc` produce `ZorphySort<T>`, and `lens` bridges to `ZorphyLens<T, V>(path: pointer, …)` so the lens layer is reused rather than duplicated. Ordering predicates live on a `Comparable`-bounded extension and substring predicates on a `String`-specialised one, so `contains` and `lessThan` are unavailable on fields where they are meaningless. `ZorphyFieldListX.byPointer` resolves a pointer against the generated `all` registry, which is precisely the resolver `ZorphyFilter.fromWire` and `ZorphySort.fromWire` require — unknown pointers and unknown operators throw `FormatException`, on the stated principle that a silently mismatched remote predicate is worse than a loud one.

Sources: [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L69-L99), [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L105-L144), [zorphy_query_predicates.dart](zorphy_annotation/lib/src/zorphy_query_predicates.dart#L22-L48), [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L128-L146)

## Verification: AOT Execution, Not Introspection

The acceptance test for the descriptor is unusual and worth understanding, because it is the only thing that actually proves "reflection-free". It runs the real `build_runner` output from `example/`, strips the `part of` directive, compiles a probe program with `dart compile exe`, and **executes the binary**. The probe defines one generic helper `roundTripGeneric<T extends ZorphyEntityBase>` that names no concrete entity type and asserts, per descriptor: `principalKeyOf` agrees with `principalKeyField.getValue`, `fields` carries the key, `fieldByPath` resolves by pointer and by bare name and misses cleanly, every field has a write bridge that round-trips a correctly typed value and rejects a mistyped one with `TypeError`, `applyPatch(a, diff(a, b)) == b`, `fromWire(toWire(b))` is `Ok` and equals `b`, conflict sets are the **exact** intersection (a subset check cannot distinguish intersection from union), and `composePatches(patch, empty)` behaves as the identity. It is exercised over a flat standalone entity and a sealed root, plus explicit cases for leaf-only changes surviving a root diff and subtype replacement failing loudly with `ArgumentError`.

Sources: [entity_descriptor_test.dart](zorphy/test/emission/entity_descriptor_test.dart#L1-L21), [entity_descriptor_test.dart](zorphy/test/emission/entity_descriptor_test.dart#L39-L74), [entity_descriptor_test.dart](zorphy/test/emission/entity_descriptor_test.dart#L200-L293), [entity_descriptor_test.dart](zorphy/test/emission/entity_descriptor_test.dart#L324-L367), [entity_descriptor_test.dart](zorphy/test/emission/entity_descriptor_test.dart#L369-L419)

## Boundaries of the Design

Stated plainly, so nothing here is over-read. The descriptor exists on entity **roots** only; if you hold a leaf type statically, use the leaf's own patch and `copyWith`. Generic entities get codecs but no descriptor, lens registry, or patch — those surfaces remain fail-closed on generics, and the composer keys the descriptor map by `className` with a null entry for a generic node. Collection-field equality is identity-based in the generated `==`, which is orthogonal to the descriptor but will make a naive round-trip assertion fail on non-scalar payloads. And the widening to `Object?` is a genuine loss of static safety at the descriptor boundary: the type error surfaces at write time as `TypeError`, not at analysis time. Where you can name the type, `<Entity>Fields` is the better surface; where you cannot, the descriptor is the only seam AOT leaves you.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L283-L287), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L94-L98), [entity_descriptor_test.dart](zorphy/test/emission/entity_descriptor_test.dart#L295-L308)

## Where to Go Next

The descriptor's `fieldByPath` is the shallow, single-entity lookup; the deep, segment-by-segment resolver with nested delegation and runtime-subtype fallback is a separate emitter and is covered in [Typed Lenses and JSON Pointer Path Resolution](17-typed-lenses-and-json-pointer-path-resolution). For the patch algebra the descriptor delegates to — `diff`, `apply`, `compose`, `invert`, and the exact conflict set behind three-way sync — read [The Nested Patch Algebra: Diff, Apply, Compose, Invert, and Three-Way Sync](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync). The trust boundary that `descriptor.fromWire` seals is documented in [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult). For how these emitters are sequenced into the library fragment and why order is load-bearing, see [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition). The AOT-execution probe pattern that verifies all of this is generalised in [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix).