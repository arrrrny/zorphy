Zorphy generates two parallel addressing surfaces for every non-intent archetype: a **statically typed lens registry** (`Product.lenses.price`) for compile-time-checked access, and a **string-keyed JSON Pointer resolver** (`Product.resolvePath('/price')`) for runtime-driven access where the field name is data rather than syntax. Both compile to the same underlying `ZorphyLens<S, V>` value, both rebuild through the class's own `copyWith`, and both are emitted without reflection so they remain valid under Dart AOT. This page documents the runtime contract, the emission anatomy, the three pointer-resolution disciplines, and the collision and casting rules that keep the generated code compilable.

Sources: [lens.dart](zorphy_annotation/lib/src/lens.dart#L1-L25), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L1-L28)

## The Two Surfaces at a Glance

The lens layer is a single `final class ZorphyLens<S, V>` holding three fields — a `path` string, a `get` closure, and a `set` closure — plus one combinator, `then`. There is no interface hierarchy, no dynamic dispatch, and no allocation at read time: generated lenses are `const` constructors referenced from `const` getters, so the Dart runtime canonicalizes them to identical instances. The JSON Pointer resolver is not a separate mechanism; it is a **factory** that returns lens values, which is why the two surfaces cannot drift apart semantically.

Sources: [lens.dart](zorphy_annotation/lib/src/lens.dart#L27-L49), [lens_test.dart](zorphy_annotation/test/lens_test.dart#L200-L217)

```mermaid
graph LR
    A["Product.lenses.price<br/>static, typed"] --> Z["ZorphyLens&lt;S, V&gt;<br/>path / get / set"]
    B["Product.resolvePath('/price')<br/>runtime, erased"] --> Z
    Z --> C["root.copyWith(field: value)<br/>the only write path"]
    Z --> T["then(child)<br/>path concatenation"]
    T --> Z
```

The diagram's prerequisite is the single fact that everything else follows from: **`ZorphyLens` is the only currency**. A field descriptor (`ZorphyField`) converts to one, a composed pointer is one, and a resolved pointer is one — so any consumer written against the lens type works unchanged across all three entry points.

Sources: [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L46-L49), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L152-L161)

| Surface | Syntax | Type information | Addressing | Emitted on |
| --- | --- | --- | --- | --- |
| Lens registry | `Product.lenses.price` | Full — `ZorphyLens<Product, double>` | Compile-time member | Concrete, non-generic, non-intent nodes |
| Lens accessor class | `ProductLenses()` | Full — one getter per writable field | Top-level class | Same set as above |
| Pointer resolver | `Product.resolvePath('/price')` | Erased — `ZorphyLens<Product, Object?>?` | Runtime string | Every non-generic, non-intent node, sealed roots and abstract intermediates included |
| Field descriptor | `ProductFields.price` | Full — `ZorphyField<Product, double>` | Compile-time member | Concrete, non-generic entity/value nodes |

Sources: [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L48-L89), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L63-L76), [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L57-L64)

## ZorphyLens: The Runtime Contract

The class documents three lens laws and the generator is built to satisfy them: **put-get** (`get(set(root, v)) == v`), **get-put** (`set(root, get(root)) == root`), and **put-put** (`set(set(root, a), b) == set(root, b)`). The reason the v3 emitter can claim these hold for *nullable* fields too — where the legacy analyzer-based generator needed a Patch round-trip — is that a v3 `copyWith` defaults each nullable parameter to a library-private `_sentinel`, so an explicit `null` reaches the field and clears it instead of being absorbed by a `field ?? this.field` idiom.

Sources: [lens.dart](zorphy_annotation/lib/src/lens.dart#L15-L24), [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L18-L23), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1592-L1603)

Composition is the only method on the class, and it is where the static and wire views are welded together:

```dart
ZorphyLens<S, Sub> then<Sub>(ZorphyLens<V, Sub> child) => ZorphyLens<S, Sub>(
  path: '$path${child.path}',
  get: (root) => child.get(get(root)),
  set: (root, subValue) => set(root, child.set(get(root), subValue)),
);
```

Because `path` concatenates, a composed lens still names its leaf as **one** JSON Pointer relative to the outer root — `/editDraft` + `/price` becomes `/editDraft/price`. The signature `then<Sub>(ZorphyLens<V, Sub> child)` is the type-level constraint that forces the outer lens's value type to equal the child's source type, which is precisely the constraint that later forbids descending through a nullable field in the pointer emitter.

Sources: [lens.dart](zorphy_annotation/lib/src/lens.dart#L51-L64), [lens_test.dart](zorphy_annotation/test/lens_test.dart#L135-L170)

Composition is associative in behaviour and concatenative in path, so `(a.then(b)).then(c)` and `a.then(b.then(c))` read and write the same leaf; the test suite pins this with a hand-written third-stage lens over a `String` (path `/0`, first-character replacement) to prove the associativity claim is not an artifact of two-level examples.

Sources: [lens_test.dart](zorphy_annotation/test/lens_test.dart#L155-L170)

## Emission Anatomy: What Lands in the Part File

`LensEmitter` contributes two things per library, computed once from the whole resolved `PolymorphicIr` rather than per hierarchy — a node's payload walks its ancestors, so a single-hierarchy view is insufficient. `registryFields` returns the `static const <Name>Lenses lenses = <Name>Lenses();` field that the composer splices *inside* each concrete class through `PolymorphicClassEmitter`'s `extraFields` hook; `lensClasses` returns the top-level `final class <Name>Lenses` specs appended to the library fragment after the classes that reference them.

Sources: [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L41-L80), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L239-L243), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L545-L550)

The emitted shape below is the one the emitter constructs from `Code(...)` fragments, and it is mirrored verbatim by a hand-written fixture the annotation package tests against:

```dart
final class ProductLenses {
  const ProductLenses();

  ZorphyLens<Product, String> get id => const ZorphyLens<Product, String>(
    path: '/id', get: _getId, set: _setId);

  ZorphyLens<Product, double> get price => const ZorphyLens<Product, double>(
    path: '/price', get: _getPrice, set: _setPrice);

  static String _getId(Product root) => root.id;
  static Product _setId(Product root, String value) =>
      root.copyWith(id: value);

  static double _getPrice(Product root) => root.price;
  static Product _setPrice(Product root, double value) =>
      root.copyWith(price: value);
}
```

Three details in that snippet are load-bearing. The lens getters are `const` and lambda-bodied so the runtime canonicalizes them. The `get`/`set` bodies are **static tear-offs**, not closures, which keeps the lens `const`-constructible. And the write always routes through `root.copyWith(...)` — the lens layer never reimplements field replacement, so a change to `copyWith` semantics propagates to every lens automatically.

Sources: [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L150-L208), [lens_test.dart](zorphy_annotation/test/lens_test.dart#L50-L102)

The payload a lens class covers is the node's **whole writable surface**: own fields first, then each ancestor's, with the first declaration of a name winning so a covariant redeclaration on the leaf keeps the leaf's narrowed type. Type text is normalized through `concreteTypeName`, which strips the synthesized v3 `$` prefix, and nullability is spelled out from `emitsQuestionMark` rather than inferred from the type string.

Sources: [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L91-L111), [emission_name_helpers.dart](zorphy/lib/src/emission/emission_name_helpers.dart#L1-L14), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L202-L212)

## Field Admission: Who Gets What

Admission is deliberately asymmetric between the two surfaces, and the asymmetry is the single most useful thing to internalize before reading generated output.

| Node kind | `<Name>Lenses` class | `lenses` registry | `resolvePath` |
| --- | --- | --- | --- |
| Standalone concrete root | Yes | Yes | Yes |
| Sealed root (abstract) | No | No | Yes |
| Abstract intermediate | No | No | Yes |
| Concrete leaf | Yes | Yes | Yes |
| Generic node (any) | No | No | No |
| Intent (any) | No | No | No |
| Node with no writable field | No | No | Yes |

A sealed root gets no lens registry because it is abstract and has no `copyWith` to rebuild through; it *does* get a resolver, because the resolver's job is to answer safely for a receiver whose runtime type is one of the leaves. Intents are excluded from both because `IntentEmitter` emits them and they carry no `copyWith`, so a lens over one would reference a nonexistent member. Generics are excluded because a static member cannot name a class type parameter.

Sources: [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L24-L27), [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L82-L89), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L46-L79), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L634-L637)

The resolver's nested-delegation target set is computed from the same exclusion, so an intent-typed field can never produce `<Intent>.resolvePath(remainder)` — a call the generated library would not declare. That guard exists because an intent-typed entity field is a reachable shape, not a hypothetical.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L46-L58)

One scoping subtlety matters for cross-library hierarchies: the top-level per-node surfaces iterate `ir.nodes`, so the composer narrows them to `topLevelIr` when `onlyNodeQualNames` is supplied. A cross-library leaf is emitted from its own library with the base still present in `ir.nodes` for the field merge and the `extends` edge, but the base's `<Base>Lenses` class belongs to the base's library and must not be repeated.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L94-L102), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L182-L195), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L380-L386)

## JSON Pointer Resolution: The Three Disciplines

`resolvePath` is a `static` method returning `ZorphyLens<ClassName, Object?>?` and taking one `String pointer`. Its body is a Dart 3 `switch` **expression** over the pointer text — no `RegExp`, no `dart:mirrors`, no reflective field lookup — so a lookup costs one dispatch step per segment, documented as O(depth). The static return type is the erased one, which is the entire reason a single method can serve a heterogeneous payload.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L10-L27), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L107-L128)

```mermaid
flowchart TD
    P["resolvePath(pointer)"] --> N{"contains a second '/'?<br/>indexOf('/', 1) > 0"}
    N -- yes --> D["head field is a non-nullable<br/>composed class?"]
    D -- yes --> R["child.resolvePath(remainder)<br/>then compose with .then()"]
    D -- no --> F["fall through"]
    R -- null --> X["return null"]
    N -- no --> F
    F --> S["switch (pointer)"]
    S --> V["visible here:<br/>root.field / copyWith"]
    S --> U["subtype-only:<br/>switch (root) on runtime type"]
    S --> Z["_ => null"]
```

The prerequisite for reading the diagram is the field classification the emitter performs before building any body: `_visibleFields` (own plus inherited, first declaration wins) and `_subtypeOnlyFields` (carried by a strict subtype but not visible on this node, recorded per concrete leaf with the type *as declared there*).

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L266-L310)

**Discipline 1 — visible here.** The field is part of the node's own payload. Read is `root.<field>`; write is `root.copyWith(<field>: value as <Type>)` for a concrete leaf. For a sealed node the write becomes a `switch (root)` over every concrete leaf below it, each arm rebuilding through that leaf's own `copyWith`; the switch is exhaustive because every leaf of a visible field carries it, so no default arm is emitted.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L20-L23), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L196-L222)

**Discipline 2 — subtype-only.** The field exists only on some strict subtype, so both closures dispatch on the **runtime** subtype. The read's fallback arm answers `null`; the write's fallback returns the receiver unchanged. This is what makes `Event.resolvePath('/version')` safe to call on a plain `Event`: the lens always resolves, and the *lens application* degrades instead of throwing.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L24-L27), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L224-L252)

The fallback arm is dropped when the field's cases cover *every* concrete leaf below the node — otherwise the `_ => null` arm would be unreachable and the analyzer's `unreachable_switch_case` would fire. The coverage test compares actual leaf names rather than counts, because a subset with a coincidental length match would silently emit a non-exhaustive switch.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L254-L264)

**Discipline 3 — nested descent.** A pointer with a second `/` is split at `indexOf('/', 1)`; the head must name a visible field whose type is a **bare, non-nullable** reference to another node that will carry a `resolvePath`. The remainder is handed to that type's own resolver, and the two lenses are joined with `then`. A nullable nested value (`Address?`) is deliberately *not* a descent head: the composed lens would have to be `ZorphyLens<Node, Address?>` while the child resolver is `ZorphyLens<Address, …>`, and `then` requires the outer value type to equal the child's source type. It stays an addressable leaf, and `/shippingAddress/street` answers `null` through the final arm.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L93-L105), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L142-L166), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L332-L343)

The emitted nested arm, for a state carrying an `EditDraft`:

```dart
final separator = pointer.indexOf('/', 1);
if (separator > 0) {
  final remainder = pointer.substring(separator);
  if (pointer.startsWith('/editDraft/')) {
    final nested = EditDraft.resolvePath(remainder);
    if (nested == null) return null;
    return ZorphyLens<ProductUiState, EditDraft>(
      path: '/editDraft',
      get: (root) => root.editDraft,
      set: (root, value) => root.copyWith(editDraft: value as EditDraft),
    ).then(nested);
  }
}
return switch (pointer) { /* … */ _ => null };
```

Nested delegation is derived only from *visible* fields, so a composed field carried solely by a strict subtype is not a legal head on this node — a pointer descending through one answers `null`. And only a bare class reference qualifies: `List<T>` and `Map<K, V>` are collections the pointer does not descend into.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L83-L88), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L335-L343)

## Erased Reads, Typed Writes, and the Cast Discipline

Every arm the resolver emits writes `value as <Type>` before handing it to `copyWith`. The lens generic is `Object?` because the pointer is data, but the underlying `copyWith` is typed, so the cast is where a mistyped runtime write fails — as a `TypeError`, the same contract `copyWith` and `ZorphyField.asObject` have. The nested arm carries the cast too, explicitly, so the arm stays safe if the nested lens type is ever widened.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L152-L177), [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L51-L67)

| Concern | Typed lens | Pointer resolver |
| --- | --- | --- |
| Value type | Exact (`ZorphyLens<Product, double>`) | Erased (`ZorphyLens<Product, Object?>`) |
| Bad write | Rejected at compile time | `TypeError` at write time |
| Unknown field | Compile error (`undefined_getter`) | `null` from `resolvePath` |
| Field absent on receiver | Impossible by construction | `null` on read, receiver unchanged on write |
| Composition | `then`, statically checked | `then` under the hood, string-concatenated |

Sources: [lens.dart](zorphy_annotation/lib/src/lens.dart#L27-L49), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L107-L128)

A node that declares its own member named `resolvePath` keeps it — emitting the static would be a duplicate member the analyzer rejects. The reserved-name set the class emitter maintains for union-root member forwarding includes both `lenses` and `resolvePath`, so a forwarded user static cannot shadow the generated surface either.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L70-L79), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L784-L802)

## Name Collision Discipline

Both emitters follow one convention: **rename, and only if renaming fails, decline.** `LensEmitter` walks the candidates `lenses` → `lensesView` → `$$lenses`, skipping any name a field or ancestor already occupies; a node occupying all three gets no registry rather than an uncompilable class. A node with no writable field likewise gets no registry, because the registry would reference a `<Name>Lenses` class that was never emitted.

Sources: [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L52-L56), [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L113-L123)

Helper names get their own uniqueness pass. `_get<X>` / `_set<X>` statics must be unique across the whole generated class *including the public field getters*, or two fields differing only in their first letter (`title` / `Title`) would emit duplicate `_getTitle` statics that do not compile. The allocator prefixes an extra `_` until the name is free and registers it, so the getter and setter references and their declarations always agree.

Sources: [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L126-L130), [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L213-L222)

The `<Entity>Fields` emitter applies the identical rule to its aggregate registry (`all` → `allFields` → `$$all`), and documents the lens registry as the precedent. Recognizing this pattern across emitters is the fastest way to predict what a collision-heavy model will generate.

Sources: [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L98-L108)

## Pointers Beyond the Lens Layer

JSON Pointers appear in three other places, and knowing which one a subsystem means prevents conflation.

`ZorphyField<T, V>` carries a `pointer` alongside `name` and `jsonKey`, and exposes a `lens` getter that is literally `ZorphyLens<T, V>(path: pointer, get: get, set: set)` — the field descriptor is a lens with query predicates attached, not a competing abstraction. Its `asObject` getter produces a *new* descriptor whose `set` performs the `as V` check itself, which is what makes a heterogeneous `List<ZorphyField<T, Object?>>` writable; the extension `byPointer` then resolves a wire pointer against that list in linear time.

Sources: [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L1-L13), [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L19-L49), [zorphy_field.dart](zorphy_annotation/lib/src/zorphy_field.dart#L135-L144)

`ZorphyEntityDescriptor.fieldByPath` accepts either `'/name'` or `'name'`, stripping a leading slash and scanning the descriptor's field list — a *flat, single-segment* lookup over the entity's visible fields, with no descent. It is the reflection-free seam a generic container uses when it holds only `ZorphyEntityDescriptor<T>`.

Sources: [zorphy_entity_descriptor.dart](zorphy_annotation/lib/src/zorphy_entity_descriptor.dart#L54-L59), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L377-L398)

Patches use pointers as **paths, not addresses**: `changedPaths` renders each touched field as `/<field>`, expanding nested sub-patches so `/address/street` and `/address/city` are distinct, and `conflictingPaths` compares at token boundaries so `/previousAddress` conflicts with `/previousAddress/street` while sibling leaves stay disjoint. That is a different concern from lens addressing, and the two share only the RFC 6901 surface syntax.

Sources: [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L43-L70), [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L81-L100), [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L149-L160)

## Verification and the Performance Contract

The lens/pointer surface is verified at three levels, and each level catches a different class of regression. The annotation package tests `ZorphyLens` in isolation against hand-written mirrors of generated code — laws, composition, associativity, const canonicalization. The generator package runs a true end-to-end test over the **real** `build_runner` output from `example/`, provisions a probe package on demand, analyzes it, compiles it with `dart compile exe`, and executes it under AOT.

Sources: [lens_test.dart](zorphy_annotation/test/lens_test.dart#L104-L229), [issue_230_v3_lenses_e2e_test.dart](zorphy/test/generation/issue_230_v3_lenses_e2e_test.dart#L1-L34)

The executed probe asserts the three disciplines against generated classes: shared pointers resolving for any subtype, subtype-only pointers resolving where applicable and answering `null` (never throwing) where not, an unknown pointer answering `null`, and a nested `/editDraft/price` whose `set` preserves siblings. It then guards latency as a **ratio** — 200k `resolvePath` lookups against a 200k direct-lens baseline measured in the same process — so a busy or GC-paused host slows both loops together and cannot red a correct O(depth) resolver.

Sources: [issue_230_v3_lenses_e2e_test.dart](zorphy/test/generation/issue_230_v3_lenses_e2e_test.dart#L195-L265)

Because wall-clock guards flake under host load, a deterministic structural probe carries the same ground with zero timing: it reads the generated part file and asserts `switch (pointer)` tables are present and that the output contains neither `RegExp` nor a `dart:mirrors` import. The benchmark's Guard 3 measures the *full polymorphic read* — `resolvePath` plus the lens `get`, since the subtype switch lives in the `get` — against a 200 ns budget, while asserting the nested composed pointer for correctness only.

Sources: [deterministic_structural_guards_test.dart](zorphy/test/audit/deterministic_structural_guards_test.dart#L1-L27), [_structural_probe.dart](zorphy/test/audit/_structural_probe.dart#L104-L185), [cost_guards_runner.dart](zorphy/benchmark/cost_guards_runner.dart#L138-L197)

| Verification layer | Proves | Fails when |
| --- | --- | --- |
| `zorphy_annotation/test/lens_test.dart` | Lens laws and `then` semantics | The runtime class changes behaviour |
| `issue_230_v3_lenses_e2e_test.dart` | Real generated output compiles, runs under AOT, meets a latency ratio | A surface is dropped from the composer or stops compiling |
| `_structural_probe.dart` | Switch-table shape, no regex, no mirrors | A reflective or regex resolver is introduced |
| `cost_guards_runner.dart` Guard 3 | Polymorphic read latency < 200 ns | The subtype dispatch regresses |

Sources: [lens_test.dart](zorphy_annotation/test/lens_test.dart#L173-L198), [issue_230_v3_lenses_e2e_test.dart](zorphy/test/generation/issue_230_v3_lenses_e2e_test.dart#L69-L151), [_structural_probe.dart](zorphy/test/audit/_structural_probe.dart#L160-L182), [cost_guards_runner.dart](zorphy/benchmark/cost_guards_runner.dart#L172-L196)

## Boundaries and Non-Goals

Four limits are structural rather than accidental, and each is enforced at emission time so the failure is a `null` or an absent surface rather than broken code. Pointers do not descend into collections. Pointers do not descend through a nullable composed field. Generic nodes receive no lens or resolver surface at all, because a static member cannot name a class type parameter. Intents receive neither, because they carry no `copyWith` to rebuild through.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L93-L105), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L335-L343), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L66-L69), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L634-L637)

Two resolution caveats are documented in the emitter itself and worth carrying forward: `_nodeByName` assumes a single-library graph where `cleanName` is unique, and a multi-library `PolymorphicIr` with two libraries sharing a name silently picks the first — the same first-match caveat `nodeFor` and `rootFor` document. Nested resolution also answers `null` for a descent through a subtype-only composed field, which is consistent with the safe-null contract but explicit rather than derived.

Sources: [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L83-L88), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L345-L356)

## Where to Go Next

The lens layer is the *typed* read/write seam; the descriptor layer is the *generic* one. [Reflection-Free Entity Descriptors and Type-Safe Field Selectors](16-reflection-free-entity-descriptors-and-type-safe-field-selectors) covers how `ZorphyField` and `ZorphyEntityDescriptor` reuse the pointer vocabulary for query construction and generic containers. [The Nested Patch Algebra: Diff, Apply, Compose, Invert, and Three-Way Sync](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync) explains the other meaning of a JSON Pointer in this codebase — the conflict-set paths a three-way sync surfaces. For how these emitters get spliced into the class body alongside codecs and patches, see [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition); for why the v3 path needed IR-native twins of the legacy analyzer-based generators, see [The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution).