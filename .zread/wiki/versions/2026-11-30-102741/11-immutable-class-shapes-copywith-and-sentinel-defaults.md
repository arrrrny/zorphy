Every Zorphy archetype compiles down to a small, predictable set of Dart 3 constructs: a **`sealed` root**, one or more **`final` leaves**, a named **`fromTrusted` constructor** that acts as the trust boundary, value-semantics members (`==`, `hashCode`, `toString`), and a three-part **`copyWith`** surface backed by a library-private **sentinel**. This page explains how the class emitter produces those shapes, why `copyWith` is a getter returning a typed callable rather than a method, and how the sentinel makes an explicit `null` mean "clear this field" instead of "keep it." It is the generated-surface companion to the pipeline described in [The Build Pipeline](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts) and [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition).

## The Three Layers of a Generated Class

Before examining individual members, it helps to see the three cooperating layers the emitter produces for a single concrete leaf. The **class shape** carries the storage and value semantics; the **copyWith trio** (public interface, private carrier, and the getter that ties them together) provides typed, sentinel-aware copying; and the **sentinel declaration** is a single library-level constant that the carrier defaults to. The diagram below shows how a leaf's members reference each layer.

```mermaid
classDiagram
    class LeafClass {
        +final T field
        +const fromTrusted({...})
        +LeafCopyWith get copyWith
        +operator ==(other)
        +int get hashCode
        +String toString()
    }
    class LeafCopyWith {
        <<abstract interface>>
        +Leaf call({T? field})
    }
    class _LeafCopyWith {
        <<final carrier>>
        +Object field
        +Leaf call({Object? field = _sentinel})
    }
    class SentinelDecl {
        <<library-private>>
        +final class _ZorphyCopyWithSentinel
        +const Object _sentinel
    }
    LeafClass --> LeafCopyWith : copyWith getter returns
    _LeafCopyWith ..|> LeafCopyWith : implements (contravariant)
    LeafClass ..> _LeafCopyWith : constructs
    _LeafCopyWith ..> SentinelDecl : default value
```

The class shape and its value methods are assembled in `_valueMethods`, which always emits the copyWith getter, equality, hashing, and string rendering together for a concrete leaf. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1401-L1415)

## The Immutable Class Shape

Zorphy's immutability model is enforced structurally by Dart's class modifiers rather than by convention. A hierarchy resolves to a tree of `ZorphyNodeIr` nodes, and the emitter walks that tree to decide each node's modifier: any node that is **not** a concrete leaf becomes `sealed` (closing the hierarchy to out-of-library subtypes), while a **concrete leaf** becomes `final` and redeclares every field as `final`. The archetype marker interface (`ZorphyEntityBase<Id>`, `ZorphyValueBase`, etc.) is chosen from the node's `ArchetypeKind`, not a binary entity/value test, so a `@ZorphyState` hierarchy correctly implements `ZorphyStateBase`.

A `final` collection field prevents **reassignment** but does not prevent **mutation**. The generated `List.of` snapshot is growable, so a caller who obtains the stored list through the generated field can modify it, which in turn changes the class's value equality and hash. Treat the immutability guarantee as structural (no field reassignment) rather than deep (no collection mutation).

| Node role | Modifier | Fields | Constructor | Extends |
|-----------|----------|--------|-------------|---------|
| Sealed root | `sealed class` | abstract getters | `const` (no-arg) | nothing (or a cross-library base) |
| Sealed intermediate | `sealed class` | abstract getters (+`@override`) | `const` (no-arg) | nearest sealed ancestor |
| Concrete leaf | `final class` | `final` fields (+`@override` for inherited) | `fromTrusted` (+`const` when fieldless) | nearest ancestor |

The leaf-versus-sealed decision, the field redeclaration, and the archetype base selection all live in `_classSpec`, where a leaf redeclares inherited fields as `@override final` and a sealed node declares them as abstract getters. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L399-L510), [archetype_bases.dart](zorphy_annotation/lib/src/archetype_bases.dart#L11-L36)

A subtle correctness rule governs the `extends` edge: a leaf extends its **nearest** sealed ancestor, never the root when an intermediate sits between them, because Dart requires the superclass to be the immediate polymorphic neighbour. The field union a leaf redeclares is computed by `_withInheritedFields`, which walks ancestors farthest-first so a nearer declaration (and the leaf's own) wins, substituting each ancestor's type parameters positionally into the leaf's scope so a generic `Root<T>` under `Child<U>` redeclares `final U value` rather than an out-of-scope `T`. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L554-L587)

## The `fromTrusted` Constructor and the Trust Boundary

The generated leaf never exposes a bare default constructor with public setters; instead it exposes a single named constructor, `fromTrusted`, whose name encodes the contract: **the caller asserts the data is already valid**, and the constructor's only job is to store it. Requiredness is derived directly from field nullability — a non-nullable field becomes a `required` named parameter, while a nullable field becomes optional so the `null` it exists to allow is not rejected. This logic is in `_fromTrustedConstructor`, which places parameters in `optionalParameters` with `named`/`required` set because `code_builder` only renders `{…}` for optional parameters.

The one place `fromTrusted` does defensive work is **collection fields**. A `List`, `Set`, or `Map` is copied in the initializer list (`items = List<String>.of(items)`), so a caller that keeps and later mutates the collection it passed cannot change an already-built value. That initializer list is exactly what drops `const`: a constructor with an initializer list cannot be constant, so a class with at least one collection field emits a **non-const** `fromTrusted`, while a scalar-only class keeps the `const` form. The snapshot expression is produced by `_collectionSnapshot`, which strips only the outer nullable suffix so inner element nullability (`List<String?>`) survives. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L664-L780)

```mermaid
flowchart TD
    A[fromTrusted called] --> B{Any collection field?}
    B -- No --> C[const fromTrusted<br/>required non-null / optional nullable]
    B -- Yes --> D[non-const fromTrusted]
    D --> E[initializer list:<br/>field = List.of(field) - null-guarded]
    C --> F[store fields as final]
    E --> F
```

## Value Semantics: Equality, Hashing, and String Rendering

Because the classes are immutable, value equality is well-defined and the emitter generates it. The `==` override short-circuits on `identical`, guards on the runtime type so a sibling leaf never compares equal to another leaf, and then compares every field. The critical nuance is that a snapshotted collection (or a value typed by a class type parameter, which may hold a collection at runtime) is a **different instance** on every value, so a plain `==` would compare identities and break `value == value.copyWith()`. Those fields route through `ZorphyCollections.equals(...)` instead, a shadow-proof static helper in the annotation package. `hashCode` uses `Object.hashAll([...])` rather than `Object.hash` so a one-field leaf and a >20-field leaf both compile, and collection fields hash through `ZorphyCollections.hash`. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1650-L1723), [equality.dart](zorphy_annotation/lib/src/equality.dart#L119-L141)

| Member | Shape | Collection / type-param handling |
|--------|-------|----------------------------------|
| `operator ==` | identity short-circuit + `other is Leaf` + per-field | `ZorphyCollections.equals(this.f, other.f)` |
| `hashCode` | `Object.hashAll([...])` (or `runtimeType.hashCode` when fieldless) | `ZorphyCollections.hash(f)` |
| `toString` | `'Leaf(f: $f, ...)'` in declaration order | none |

## CopyWith as a Typed Getter, Not a Method

The most distinctive part of the generated surface is that `copyWith` is a **getter returning a callable object**, not a method with named parameters. This design (issue #432) exists to make an invalid argument a **compile-time** error while preserving the sentinel's three-way runtime semantics. The getter's return type is a public `abstract interface class <Class>CopyWith<T>` whose `call` method types every parameter strictly (`T? staleData`), so `copyWith(staleData: 'wrong')` on a `Failed<int>` fails to compile. The getter body constructs a private `_<Class>CopyWith<T>` carrier, emitted immediately beside the leaf by `copyWithCarrierSpecs`.

The carrier is the clever half. It `implements` the public interface but **widens** each parameter to `Object?` — a valid contravariant override, since `T? <: Object?` for every `T` — and defaults nullable parameters to `_sentinel`. This is what keeps the three-way semantics at runtime while the public interface keeps strict typing at compile time. A method-shaped `copyWith({Object? staleData = _sentinel})` with an `as T?` cast would have accepted any value at compile time and crashed only at runtime; the interface/carrier split moves that failure to the analyzer. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1490-L1648)

```mermaid
sequenceDiagram
    participant User
    participant Getter as "leaf.copyWith (getter)"
    participant Carrier as "_LeafCopyWith (carrier)"
    participant Ctor as "Leaf.fromTrusted"
    User->>Getter: access .copyWith
    Getter->>Carrier: _LeafCopyWith(this)
    Note over Carrier: call({Object? field = _sentinel})
    User->>Carrier: call(field: value)  [typed by interface]
    alt field omitted (== _sentinel)
        Carrier->>Ctor: fromTrusted(field: _value.field)
    else field == null (nullable)
        Carrier->>Ctor: fromTrusted(field: null)  [clear]
    else field == value
        Carrier->>Ctor: fromTrusted(field: value as T)
    end
    Ctor-->>User: new immutable Leaf
```

The carrier's `call` body reads `_value` once (so a zero-field leaf's carrier field is never flagged `unused_field`) and then rebuilds through `fromTrusted`, applying the per-field rule: a nullable field uses `identical(field, _sentinel) ? _value.field : field as T?`, while a non-nullable field uses `field == null ? _value.field : field as T`. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1579-L1620)

For a cross-library leaf, the public interface must `implements` the superclass's `<Super>CopyWith` interface (return-type covariance) or the overriding getter fails `invalid_override`; `_copyWithSuperInterface` selects the nearest ancestor that is a concrete leaf **in its own library** and binds the parent's type parameters with the child's own. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1417-L1480)

## The Sentinel and Three-Way Semantics

The sentinel solves a fundamental ambiguity: with a plain `Object? field` parameter, `copyWith(field: null)` is indistinguishable from omitting the field, so you could never clear a nullable field. The sentinel is a value **no caller can construct or pass**, so `identical(field, _sentinel)` reliably means "the argument was omitted." The three outcomes are:

| Call | Parameter state | Result |
|------|-----------------|--------|
| `copyWith()` | omitted → `_sentinel` | keep current value |
| `copyWith(field: null)` | explicit `null` | clear to `null` (nullable fields) |
| `copyWith(field: v)` | a value | replace with `v` |

Crucially, the sentinel is not a bare `const Object()`. Dart **canonicalizes** const objects, so a `const Object()` a caller passes would be `identical` to the sentinel and an explicit value would be misread as omission. The emitter therefore declares a **dedicated private type** `_ZorphyCopyWithSentinel` with a const constructor and a single canonical `const Object _sentinel = _ZorphyCopyWithSentinel()`. No caller can construct that private type, so `identical(...)` means exactly "omitted." These declarations are produced by `_sentinelDeclarations`. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L131-L140), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1747-L1780)

Note that a *separate* sentinel, `const Object _unset = Object()`, appears in the IR layer itself (`polymorphic_ir.dart`) to let `ZorphyNodeIr.copyWith` distinguish "leave `principalKey` unchanged" from "set it to null." That is an internal build-time sentinel and is distinct from the emitted `_sentinel` that appears in consumer code. Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L18-L20), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L493-L533)

## Sentinel and Declaration Scoping

Because `_sentinel` and `_ZorphyCopyWithSentinel` are **library-private**, they must be declared exactly once per generated part file. Emitting them per hierarchy would be a `duplicate_definition` error; emitting them when no leaf has a nullable field would be an `unused_element` warning. The composer resolves this by scanning every emitted leaf (and its ancestors) for a nullable field, setting `needsSentinel` only when one exists, and passing `includeSentinelDeclarations: firstRoot && needsSentinel` so exactly the first non-intent hierarchy carries the declarations. The lower-level `emitNode` path emits them unconditionally because it produces a self-contained single-node fragment. Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L250-L335), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L306-L396)

The composer also guards a naming hazard the copyWith trio introduces: a concrete leaf's public interface is named `<Class>CopyWith`, a **top-level** declaration. If a model class literally named `$TaskCopyWith` sits beside `$Task` in the same library, the two clean to the same name and the library would fail `duplicate_definition`. Rather than emit broken code, the composer throws `ArgumentError` naming the collision, mirroring the fail-closed posture used elsewhere in the pipeline. Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L196-L238)

## Constructor Defaults as Fallback Values

The final piece is the **field-formal default**. When an author writes `const $Idle({this.count = 0})`, the resolver reads `parameter.defaultValueCode` off the source constructor and records it on the field as `constructorDefault`. A generated `fromTrusted` makes every non-nullable field required, so a union root/body factory that omitted a defaulted field could not redirect to it. Carrying the default lets the emitter supply the author's own value in the body-factory fallback (`idle()` becomes `Idle.fromTrusted(count: 0)`) instead of emitting a call that cannot compile. The defaults are extracted in the resolver's constructor scan and threaded through `_ownFields` into each `PolymorphicField`. Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L366-L420), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L151-L158), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L664-L678)

The redirect-versus-body-factory decision that consumes these defaults lives in `_emitVariantFactories`: a factory is a `const` redirect only when its parameters exactly match the target's required set with no declared defaults and the target `fromTrusted` is const; otherwise it becomes a body factory that forwards each declared parameter to its bound field and fills any omitted-but-required target field with `constructorDefault`. Sources: [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L885-L951)

## Summary and Where to Go Next

The generated immutable class is a composition of four orthogonal guarantees: **structural immutability** via `sealed`/`final` and `final` fields, a **single trust-boundary constructor** (`fromTrusted`) that defensively snapshots collections, **value semantics** that route collection and type-parameter fields through content-based helpers, and a **typed, sentinel-backed `copyWith`** whose three-way behavior is enforced by a private carrier type no caller can forge. Together they give archetype classes Freezed-like ergonomics with compile-time argument checking and no runtime code generation dependency.

To see how these immutable values participate in structural updates, continue to [The Nested Patch Algebra: Diff, Apply, Compose, Invert, and Three-Way Sync](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync). For how the same classes gain `fromWire`/`toWire` trust-boundary codecs, read [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult). To understand the annotations that drive this emission, revisit [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent).