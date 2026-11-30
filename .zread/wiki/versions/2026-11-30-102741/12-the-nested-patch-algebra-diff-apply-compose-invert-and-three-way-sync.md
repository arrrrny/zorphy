A Zorphy patch is not a serialized blob of "changed fields" — it is a first-class **value** that obeys an algebra. Every generated `<Name>Patch` implements the `ZorphyPatch<T>` interface, and that interface promises five operations that compose cleanly: you can **diff** two entities into a patch, **apply** a patch to an entity, **compose** two patches into one, **invert** a patch into the one that undoes it, and render it to the **wire**. Because the operations satisfy stated algebraic laws, the same patch value can drive draft coalescing, undo stacks, and cross-process transport without any consumer needing to know which entity it belongs to. This page dissects that algebra — the sealed field-level shapes it is built from, the collection-delta variants for lists and maps, the nested-patch wrapper that lets a parent carry a child's patch, and the three-way-sync surface (`changedPaths` / `conflictingPaths` / `composePatches`) that sits on top.

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L27-L101), [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L3-L33)

## The Shape of the Algebra

Before the operations, the vocabulary. A patch is built from a small set of **sealed** field-level shapes, so a `switch` over any of them is exhaustive and a generated patch can emit one arm per field. The whole algebra is layered: a top-level entity patch holds one `PatchValue` (or `PatchNested`, or a collection delta) per field, and every layer implements the same `ZorphyPatch<T>` contract, which is what makes the layers interchangeable.

```mermaid
graph TD
    ZP["ZorphyPatch&lt;T&gt;<br/>isEmpty · apply · compose · invert · toWire"]
    PB["PatchBase&lt;TEntity, TEnum&gt;<br/>field-keyed patchMap"]
    PV["PatchValue&lt;V&gt; (sealed)<br/>PatchUnchanged · PatchSet"]
    PN["PatchNested&lt;Sub, SubPatch&gt;<br/>carries a child patch"]
    LD["ListPatchDelta&lt;E&gt;<br/>ops: List&lt;ListPatchOp&gt;"]
    MD["MapPatchDelta&lt;K,V&gt;<br/>ops: List&lt;MapPatchOp&gt;"]
    GEN["Generated &lt;Name&gt;Patch<br/>diff · with* · fromWire"]

    ZP --> PB
    ZP --> PN
    ZP --> LD
    ZP --> MD
    PB --> GEN
    GEN --> PV
    GEN --> PN
    GEN --> LD
    GEN --> MD
```

The contract itself is deliberately small — five members plus `isEmpty`/`isNotEmpty` — and each is documented with the law it must satisfy. The key design decision is that `compose` takes its argument **covariantly**, so a generated `ProductPatch` composes `ProductPatch`s and keeps its static type through the chain rather than degrading to the interface.

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L59-L101), [patch.dart](zorphy_annotation/lib/src/patch.dart#L118-L149)

| Operation | Signature | Law it satisfies |
|---|---|---|
| **Diff** | `static <Name>Patch.diff(previous, next)` | Minimal: identical / content-equal inputs yield the empty patch |
| **Apply** | `T apply(T target)` | Never mutates; empty patch returns `target` by identity |
| **Compose** | `ZorphyPatch<T> compose(covariant ZorphyPatch<T> next)` | `(a.compose(b)).apply(x) == b.apply(a.apply(x))` |
| **Invert** | `ZorphyPatch<T> invert(T before)` | `p.invert(x).apply(p.apply(x)) == x` |
| **Wire** | `Map<String, Object?> toWire()` | Unchanged fields are absent; keys are wire field names |

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L36-L89)

## Diff: The Minimal Delta

`diff` is a **static** method on the generated patch class (a static cannot see the class's type variables, so it declares its own — matching the generic `<Name>Patch.diff` shape). It begins with an O(1) `identical` fast path that returns the canonical empty patch, then records each field **only when it changed**, leaving every untouched field as `PatchValue.unchanged`. Because unchanged fields never reach the wire, a diff of two nearly-equal entities produces a tiny patch. Collection fields are compared by deep value (`zorphyCollectionEquals`) rather than by identity, and the whole new collection is set atomically — the granular per-operation delta lives on the collection-delta surface described below, not on the typed entity patch.

Sources: [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L890-L936)

```dart
// Emitted shape of a concrete diff (paraphrased from the emitter):
static ProductPatch diff(Product previous, Product next) {
  if (identical(previous, next)) return ProductPatch();
  var changes = ProductPatch();
  if (previous.title != next.title)
    changes = changes.withTitle(next.title);
  if (!zorphyCollectionEquals(previous.tags, next.tags))
    changes = changes.withTags(next.tags);
  return changes;
}
```

For a sealed hierarchy the abstract root patch cannot be instantiated, so its `diff` builds the concrete `<Root>SharedPatch` (which *is* a `<Root>Patch`), setting each shared field only when it changed. The `identical` fast path returns the empty shared patch.

Sources: [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L842-L888)

## Apply: The Zero-Copy Rebuild

`apply` never mutates its target. The emitted body short-circuits on `isEmpty` — returning the target itself, so a caller can skip the update entirely — and otherwise rebuilds through the entity's own `copyWith`, passing each field only when the patch's `PatchValue` for it `isSet` (an unchanged field keeps the target's value by not being passed). The subtype form narrows the parameter covariantly to the concrete entity, so `apply` type-checks against the leaf.

Sources: [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L808-L840)

```dart
// Emitted subtype apply:
Product apply(Product target) {
  if (isEmpty) return target;
  return target.copyWith(
    title: this.title.isUnchanged ? target.title : this.title.valueOrNull,
    tags:  this.tags.isUnchanged  ? target.tags  : this.tags.valueOrNull,
  );
}
```

The `PatchValue` fold is what makes this exhaustive and null-safe: a set value is allowed to be `null` itself, and `isSet` — not the value — is what distinguishes "set to null" from "leave alone".

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L118-L186)

## Compose: Left-to-Right Threading

`compose` threads **left to right**: `a.compose(b)` is the patch that applies `a` first and then `b`, so `(a.compose(b)).apply(x) == b.apply(a.apply(x))`. For a concrete patch, `next`'s set fields win and this patch's fields fill the rest — but only after a **kind guard** promotes `next` to the concrete type. The guard is the loud failure that prevents silent data loss: composing a sibling subtype's patch, or a subtype patch into a shared one, would drop the other side's subtype-only fields, so it throws rather than quietly losing them. The empty patch is the O(1) neutral element — `compose` returns `this` or `next` immediately when either side is empty.

Sources: [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L941-L1005)

```dart
// Emitted concrete compose (paraphrased):
ProductPatch compose(covariant ProductPatch next) {
  if (next.isEmpty) return this;
  if (next is! ProductPatch)
    throw ArgumentError.value(next, 'next', 'ProductPatch cannot compose ${next.runtimeType}');
  if (isEmpty) return next;
  return ProductPatch(
    title: next.title.isUnchanged ? this.title : next.title,
    tags:  next.tags.isUnchanged  ? this.tags  : next.tags,
  );
}
```

The three-way-sync community also exposes `composePatches` as a straight alias of `compose` with identical semantics, so a merge reads naturally without introducing a second composition behaviour to reason about.

Sources: [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L103-L111), [patch.dart](zorphy_annotation/lib/src/patch.dart#L99-L100)

## Invert: The Undo That Captures Prior State

`invert(before)` returns the patch that undoes this one **for a value that was `before`**. The generated body records the prior value of every field the patch sets, so the round-trip `p.invert(x).apply(p.apply(x)) == x` holds. The parameter stays root-typed (a covariance-narrowed version would not be a valid override) while the return type narrows to the concrete patch, which *is* covariant. When the patch carries no fields, `invert` returns `this`.

Sources: [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L1007-L1053)

The invert law is the reason a nested composition round-trips: the composed patch's inverse, applied to the composed result, restores the base exactly — verified by the three-way merge test suite.

Sources: [patch_three_way_merge_test.dart](zorphy/test/emission/patch_three_way_merge_test.dart#L141-L162)

## Collection Deltas: Operational List and Map Patches

For a list or map field, the algebra offers a **granular** alternative to whole-value replacement: `ListPatchDelta<E>` and `MapPatchDelta<K, V>`. Each is an ordered sequence of sealed operations — `ListPatchOp` (`replaceAll`, `append`, `removeAt`, `updateAt`) and `MapPatchOp` (`replaceAll`, `put`, `remove`) — and each implements the *same* `ZorphyPatch` algebra, so a delta composes, inverts, and renders exactly like an entity patch and applies through the legacy `Patch` surface.

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L273-L299), [patch.dart](zorphy_annotation/lib/src/patch.dart#L397-L425)

The `diff` for a list is **minimal**: identical or content-equal lists carry no op; a changed tail becomes an append per added item or a removal per removed item (from the end, so indexes stay valid); a same-length list with changed positions becomes one `updateAt` per position; and a structural change between unchanged neighbours falls back to a single `replaceAll`, because the op vocabulary has no insertion. `MapPatchDelta.diff` emits one `put` per added or changed key (in `next`'s order) and one `remove` per dropped key (in `previous`'s order), so the same pair always yields the same delta.

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L531-L590), [patch.dart](zorphy_annotation/lib/src/patch.dart#L691-L710)

| Aspect | `ListPatchDelta` | `MapPatchDelta` |
|---|---|---|
| Ops | `replaceAll · append · removeAt · updateAt` | `replaceAll · put · remove` |
| `compose` | concatenates op lists | concatenates op lists |
| `invert(before)` | single `replaceAll(before)` | single `replaceAll(before)` |
| `apply` | folds ops, returns fresh list | folds ops, returns fresh map |

Both deltas invert to a single wholesale `replaceAll` of the prior value: positional ops would need intermediate list states the delta does not carry, so restoring the prior value wholesale is the one shape correct for every composition.

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L619-L632), [patch.dart](zorphy_annotation/lib/src/patch.dart#L739-L747)

## Nested Patches: Carrying a Child's Patch

A parent patch does not have to store a nested value — it can store the **child's own patch** via `PatchNested<Sub, SubPatch>`. The bound `SubPatch extends ZorphyPatch<Sub>` is what lets a parent declare a precise nested patch type and still treat the field as an ordinary `ZorphyPatch` of the nested value. Every member delegates to the wrapped `patch`, so a nested patch composes, inverts, and renders exactly like the patch it wraps. `composeNested` and `invertNested` preserve the wrapper's static type parameters, which matters because a generated `invert` narrows the carry back to `PatchNested<Sub, SubPatch>`.

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L188-L271)

```mermaid
graph LR
    Parent["ParentPatch<br/>field: PatchNested&lt;Address, AddressPatch&gt;"]
    Wrap["PatchNested<br/>delegates every member"]
    Child["AddressPatch<br/>ZorphyPatch&lt;Address&gt;"]
    Parent --> Wrap
    Wrap --> Child
```

`PatchNested` also implements the legacy `Patch` surface, because that is the arm a generated `patchWith` resolves a carried field through: the parent puts one of these in its field map and the entity applies it to its own sub-value.

Sources: [patch.dart](zorphy_annotation/lib/src/patch.dart#L198-L220), [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L3-L11)

## Three-Way Sync: Paths, Conflicts, and Composition

Three-way sync layers three read-only derivations over the algebra, and the reflection-free `ZorphyEntityDescriptor<T>` exposes them generically so a container can drive them without naming the entity concretely. **`changedPaths`** names every top-level field the patch touches as a JSON pointer (`/price`, `/title`); a nested field expands its leaf pointers under the field name, so `/address/street` and `/address/city` are distinct and two edits under one object conflict only on the leaf they share. **`conflictingPaths`** returns the exact intersection both patches fight over — disjoint edits return empty, while a whole-value replacement also conflicts with any edit *beneath* it at a pointer-token boundary (`/previousAddress` vs `/previousAddress/street`), and the ancestor pointer is the one reported. **`composePatches`** is the three-way name for `compose`.

Sources: [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L43-L101), [zorphy_entity_descriptor.dart](zorphy_annotation/lib/src/zorphy_entity_descriptor.dart#L38-L72)

```mermaid
graph TD
    Base["base entity"]
    A["patch A: diff(base, local)"]
    B["patch B: diff(base, remote)"]
    CP["a.conflictingPaths(b)"]
    Merged["a.composePatches(b).apply(base)"]

    Base --> A
    Base --> B
    A --> CP
    B --> CP
    CP -->|"empty → clean auto-merge"| Merged
    CP -->|"non-empty → AppFailure.conflict"| Conflict["surface conflict"]
```

The conflict comparison is purely structural: it intersects the two `changedPaths` sets at JSON-pointer token boundaries. An overlapping scalar or a concurrent atomic list replacement returns the shared pointer; sibling leaves under one object stay disjoint; a list edit and a disjoint map edit do not conflict. This is precisely the set a three-way sync surfaces as a conflict rather than silently overwriting.

Sources: [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L81-L101), [patch_base.dart.dart](zorphy_annotation/lib/src/patch_base.dart#L149-L160), [patch_three_way_merge_test.dart](zorphy/test/emission/patch_three_way_merge_test.dart#L52-L117)

| Scenario | `conflictingPaths` result |
|---|---|
| Disjoint scalar edits (`title` vs `id`) | `∅` (clean merge) |
| Overlapping scalar (`title` vs `title`) | `{'/title'}` |
| Two nested `address` replacements | `{'/address'}` |
| Concurrent list replacement (`tags`) | `{'/tags'}` |
| List edit vs disjoint map edit | `∅` |
| Whole-value vs edit beneath it | ancestor pointer |

## The Wire Form and Trust Boundary

`toWire` renders only the fields the patch sets, keyed by wire field name — unchanged fields are absent, which is what keeps an IPC payload small. A polymorphic patch crosses a process boundary as an **envelope** (`entityType`, `patchKind`, `principalKey`, `ops`), and the decode is a trust-boundary operation: every read is an `is` test that becomes a `FieldViolation` rather than a thrown cast, and a list or map delta is decoded **all-or-nothing** so a patch that loses an operation is never silently shipped. The full codec contract is documented on the wire-codecs page.

Sources: [patch_base.dart](zorphy_annotation/lib/src/patch_base.dart#L43-L70), [patch_wire.dart](zorphy_annotation/lib/src/patch_wire.dart#L1-L73), [patch_wire.dart](zorphy_annotation/lib/src/patch_wire.dart#L339-L451)

## Where to Go Next

- To see how a patch plugs into the immutable class shape, `copyWith`, and sentinel defaults, read [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults).
- For the envelope, `FieldViolation`, and `ZorphyBoundaryResult` decode contract in full, continue to [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult).
- To see how sealed unions morph between sibling types (a different composition surface), read [Sealed Unions, Pattern Matching, and Sibling Morphing](14-sealed-unions-pattern-matching-and-sibling-morphing).
- For replay-safe intents built on the same patch/diff primitives, see [Replay-Safe Intents and Canonical Intent Digests](15-replay-safe-intents-and-canonical-intent-digests).
- For the reflection-free descriptor that exposes `diff` / `applyPatch` / `conflictingPaths` generically, read [Reflection-Free Entity Descriptors and Type-Safe Field Selectors](16-reflection-free-entity-descriptors-and-type-safe-field-selectors).