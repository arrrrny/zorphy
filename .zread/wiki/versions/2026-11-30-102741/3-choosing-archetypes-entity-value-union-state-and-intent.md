Zorphy v3 asks you one question about every class you write: **what is this thing?** You answer with exactly one annotation — `@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`, `@ZorphyState`, or `@ZorphyIntent` — and the generator derives the rest. There are no presets to pick and no `generate*` booleans to keep in sync, so the archetype is the single source of truth for the class surface you get. This page gives you the decision procedure for picking correctly, shows what each choice generates, and lists the compile-time errors that catch a wrong pick.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L1-L16), [archetype.dart](zorphy/lib/src/archetype.dart#L1-L3)

## The One-Archetype Rule and the `$` Convention

A class carries **at most one** archetype annotation. The parser walks the five archetypes in a fixed detection order and the first match wins, so a second annotation on the same class is silently ignored rather than reported. The `$` prefix on your declaration is the other half of the convention: you declare `abstract class $Product` with body-less getters, and the generated concrete class is named `Product` with the prefix stripped. Because the declaration is abstract, the analyzer can resolve `implements $Parent` links at source-analysis time even though the concrete classes do not exist yet.

Sources: [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L1-L9), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L80-L87), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L146-L155)

```mermaid
flowchart TD
    A["Class you are about to write"] --> B{"Does it have its own<br/>identity field?"}
    B -- "Yes" --> E["@ZorphyEntity<br/>(principalKey: #id)"]
    B -- "No" --> C{"Is it a closed set of<br/>alternatives?"}
    C -- "Yes" --> U["@ZorphyUnion<br/>+ redirecting factories"]
    C -- "No" --> D{"Does it cross a trust<br/>boundary as a command?"}
    D -- "Yes" --> I["@ZorphyIntent<br/>(replaySafe: ...)"]
    D -- "No" --> S{"Does it narrate a<br/>screen / lifecycle?"}
    S -- "Yes" --> ST["@ZorphyState"]
    S -- "No" --> V["@ZorphyValue"]
```

## The Five Archetypes at a Glance

| Annotation | Required argument | Identity | Lowers to IR kind | Marker base emitted | Reach for it when |
| --- | --- | --- | --- | --- | --- |
| `@ZorphyEntity(principalKey: #id)` | `principalKey` on the root | Yes, inherited by subtypes | `entity` | `ZorphyEntityBase<Id>` | an aggregate or event root that other things reference by id |
| `@ZorphyValue()` | none | None | `value` | `ZorphyValueBase` | an immutable value object, no identity |
| `@ZorphyUnion()` | none (variants via factories) | None | `value` + `isUnion` | `ZorphyUnionBase` | a closed discriminated set of sibling variants |
| `@ZorphyState()` | none | None | `state` | `ZorphyStateBase` | a composed/mutable UI or process state node |
| `@ZorphyIntent(replaySafe: true)` | `replaySafe` (no default) | None | `intent` | `ZorphyIntentBase` | a command replayed across a trust boundary |

Every archetype also accepts `discriminator` (the wire field carrying the subtype tag, default `'kind'`) and — except `@ZorphyUnion` — `explicitSubTypes` for subtypes the generator cannot infer from the same library. Note the asymmetry in the table: **`@ZorphyUnion` has no `explicitSubTypes`**, because a union declares its variant set through redirecting factory constructors instead.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L18-L100), [archetype_bases.dart](zorphy_annotation/lib/src/archetype_bases.dart#L11-L36), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L56-L62)

## `@ZorphyEntity` — Identity You Can Reference

Choose entity when another object needs to point at this one. The root declares `principalKey: #id`, and the resolver makes that key **inherited**: a subtype's own `principalKey: null` means "inherit from the root", and the generator emits the `principalKey` getter exactly once, on the root. The key must name a field that exists, is non-nullable, and is a `String` or an `int` — `ZORPHY_E001` fires at generation time otherwise, which is why the CLI scaffold declares the identity field even when you listed none.

The entity archetype is also the only one that unlocks the full aggregate tooling: the reflection-free `ZorphyEntityDescriptor<T>` registry is gated on `archetype == entity` plus a non-generic root that carries a principal key, and the `<Name>Patch` diff/apply surface is emitted for entity (and state) hierarchies only.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L18-L43), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L611-L637), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L777-L788), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L94-L98), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L337-L345)

```dart
@ZorphyEntity(principalKey: #id)
abstract class $Notification {
  String get id;
  String get title;
}

@ZorphyEntity()
abstract class $OrderNotification implements $Notification {
  String get orderId; // inherits `id` and the principalKey getter
}
```

## `@ZorphyValue` — The Default When Nothing Else Applies

A value object is immutable data with no identity. It is the right answer for a DTO, a coordinate, a message payload — anything you compare by content rather than by id. Values are the safest default in the set, because the no-boolean-flags lint deliberately exempts them: a `bool` on a value or entity is treated as a domain fact by construction, so `inStock` needs no annotation.

Values also participate in polymorphism as the **variant** annotation of choice. In the union example below, `$Loading` and `$Ready` are `@ZorphyValue` classes that `implements $AsyncStatus`; the resolver treats a factory target as a leaf of the union's hierarchy even when the variant carries no archetype annotation of its own.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L88-L100), [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L163-L181), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L74-L98)

## `@ZorphyUnion` — Closed Sets and Exhaustive Switches

A union is a **closed** discriminated set: you name the variants with redirecting factory constructors on the root, and each target must be concrete and a subtype of the union. The generator reads the variant set from `redirectedConstructor`, never from source text, and re-emits each factory as a `const factory <Union>.<name>(...) = <Variant>.fromTrusted;` so a consumer can construct a variant through the root without importing the variant class.

Two constraints are worth internalizing. First, a redirecting factory cannot target an abstract class, so union variants are concrete — the fixture convention is `@ZorphyValue() class $Loading implements $AsyncStatus`. Second, a variant that also declares `implements` on a *different* root loses its union edge and reports `ZORPHY_E002` rather than failing silently; a variant implementing its *own* union root is the normal shape and is accepted.

The union is the only archetype that gets `when` / `maybeWhen` matcher extensions, emitted unconditionally on the root because the root is the only node that knows the whole closed variant set.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L59-L65), [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L211-L261), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L257-L281), [polymorphic_matcher_emitter.dart](zorphy/lib/src/emission/polymorphic_matcher_emitter.dart#L39-L47), [v3_archetypes.dart](zorphy/example/lib/v3_archetypes/v3_archetypes.dart#L56-L76)

```dart
@ZorphyUnion()
abstract class $AsyncStatus {
  factory $AsyncStatus.loading() = $Loading;
  factory $AsyncStatus.ready(String value) = $Ready;
}

@ZorphyValue()
class $Loading implements $AsyncStatus {
  const $Loading();
}
```

## `@ZorphyState` — When a Boolean Should Have Been a Subtype

State is for a composed node in a possibly-sealed hierarchy: a screen model, a wizard step, a process snapshot. It carries no identity, gets a `ZorphyStateBase` marker, and participates in patches and sibling morphing like an entity does.

The archetype's real distinguishing property is that it is **in scope for `ZORPHY_LINT_NO_BOOL_FLAGS`**. A lifecycle boolean (`isLoading`, `hasError`, `isError`, `isFetching`, …) or a behavioral switch (`isRetry`, `silent`, `noCache`, or anything prefixed `force` / `skip` / `bypass`) on a state node fails the build, because that boolean is the exact shape the archetype system exists to replace with subtypes. If the boolean is genuinely part of the domain, annotate it once with `@ZorphyDomainBool()` on either the getter or the field and the lint skips it.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L45-L57), [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L61-L90), [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L98-L141), [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L102-L134)

| Field name on a state/intent/union node | Verdict |
| --- | --- |
| `isLoading`, `hasError`, `isFetching` | rejected — model an `AsyncSlice<T>` or subtypes |
| `forceRefresh`, `skipValidation`, `bypassCache` | rejected — prefix match |
| `isRetry`, `silent`, `noCache` | rejected — exact behavioral name |
| `inStock` with `@ZorphyDomainBool()` | allowed — exempted explicitly |
| `inStock` on `@ZorphyEntity` / `@ZorphyValue` | allowed — archetype is exempt |
| `String get isLoading` | allowed — only `bool` fields are candidates |

## `@ZorphyIntent` — Replay-Safety Is Not Optional

An intent is a command whose payload is replayed across a trust boundary, so `replaySafe` is a **required** constructor argument with no default: every intent must make the decision explicit, and leaves may override it. The generated surface is the widest of the five for its own concern — an `intentName`, a canonical `intentDigest()` (SHA-256 over canonical JSON with sorted keys), and a validated `fromWire` — and the intent hierarchy is emitted by a dedicated emitter rather than the shared class emitter.

Because the payload is hashed and replayed, the resolver applies two extra generation-time checks that no other archetype gets. `ZORPHY_E004` rejects a field whose type has no canonical JSON form (`DateTime` and custom classes are not on the allowlist), and `ZORPHY_E005` rejects a field named after the hierarchy's discriminator, which would collide with the wire tag and lose the intent name from `toWire()`. Both fail generation rather than emitting a method that compiles and throws at replay time.

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L67-L86), [intent.dart](zorphy_annotation/lib/src/intent.dart#L1-L40), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L826-L905), [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L1-L11), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L40-L47)

```dart
@ZorphyIntent(replaySafe: false)
abstract class $CartIntent {
  String get cartId;
}

@ZorphyIntent(replaySafe: true)
abstract class $AddToCartIntent implements $CartIntent {
  String get sku; // String is canonical — passes ZORPHY_E004
}
```

## What Each Choice Actually Generates

The archetype decides the surface as much as the class shape does. This matrix is the practical difference between two otherwise identical declarations.

| Generated surface | Entity | Value | Union | State | Intent |
| --- | --- | --- | --- | --- | --- |
| `sealed` root + `final` leaf classes | ✅ | ✅ | ✅ | ✅ | ✅ (own emitter) |
| `fromWire` / `toWire` boundary codec | ✅ | ✅ | ✅ | ✅ | ✅ |
| `<Name>Patch` diff/apply family | ✅ | ❌ | ❌ | ✅ | ❌ |
| `ZorphyEntityDescriptor<T>` + field selectors | ✅ | ❌ | ❌ | ❌ | ❌ |
| `<Name>Fields` selector registry | ✅ | ✅ | ❌ | ❌ | ❌ |
| Typed lenses + `resolvePath` JSON pointer | ✅ | ✅ | ✅ | ✅ | ❌ |
| `when` / `maybeWhen` matchers | ❌ | ❌ | ✅ | ❌ | ❌ |
| `changeTo<Sibling>` morphing | ✅ | ✅ | ✅ | ✅ | ❌ |
| `<Name>MockData` seed builder | ✅ | ✅ | ✅ | ✅ | ✅ |
| `<Name>WireFixtures` | ✅ | ❌ | ❌ | ❌ | ✅ |
| `samplePatch()` on the mock | ✅ | ❌ | ❌ | ❌ | ❌ |
| In scope for no-bool-flags lint | ❌ | ❌ | ✅ | ✅ | ✅ |

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L12-L56), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L418-L432), [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L82-L89), [json_pointer_emitter.dart](zorphy/lib/src/emission/json_pointer_emitter.dart#L50-L69), [entity_fields_generator.dart](zorphy/lib/src/emission/entity_fields_generator.dart#L57-L65), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L222-L231), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L808-L811)

## Rules That Cross Archetype Boundaries

Three invariants hold regardless of which archetype you picked, and knowing them prevents most surprises. **A hierarchy dispatches on one discriminator, owned by the root** — a subtype's own `discriminator:` cannot change it, because a hierarchy that dispatched on two keys could never round-trip. **Siblings must share an archetype**: a subtype whose archetype differs from its declared parent reports `ZORPHY_E002`, and the message names both annotations. **Discriminator values must be unique within a hierarchy** — the value is snake_case of the class name by default, and a collision reports `ZORPHY_E003`.

| Code | Meaning | Archetype scope |
| --- | --- | --- |
| `ZORPHY_E001` | root entity missing `principalKey`, or the key is missing / nullable / not `String` or `int` | entity roots |
| `ZORPHY_E002` | subtype mixes incompatible archetypes, or a union variant claims a second parent | all |
| `ZORPHY_E003` | two nodes in one hierarchy share a `discriminatorValue` | all |
| `ZORPHY_E004` | intent field type has no canonical JSON form | intent |
| `ZORPHY_E005` | intent field name collides with the discriminator key | intent |
| `ZORPHY_LINT_NO_BOOL_FLAGS` | behavioral / lifecycle boolean | state, intent, union members |

Every one of these is an error, and the shared-part builder throws `InvalidGenerationSourceError` before writing any output, so a wrong archetype choice fails `dart run build_runner build` with a rendered message rather than producing subtly broken code.

Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L582-L609), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L797-L824), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L45-L109), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L575-L581), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L56-L62)

## Scaffolding the Archetype You Chose

Both the CLI and the MCP server take the archetype as a named parameter with `entity` as the default, so the choice is explicit in the command that creates the file. Two archetype-specific arguments exist: `--principal-key` (default `id`) for entities and `--replay-safe` / `--no-replay-safe` for intents, where omitting the flag entirely is an error rather than an implicit `false`.

```bash
# entity (default archetype) with an explicit principal key
zorphy create -n Product --archetype entity --principal-key id --field title:String

# union with one variant
zorphy create -n PaymentMethod --archetype union --variant CreditCard:cardNumber:String

# intent — replaySafe must be decided
zorphy create -n RefundIntent --archetype intent --no-replay-safe --field orderId:String
```

The validator enforces the archetype's own preconditions at scaffold time: an intent without `replaySafe` throws, an entity's principal key must be a valid Dart identifier, and a union requires at least one variant with a unique, non-keyword factory name.

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L72-L99), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L111-L129), [mcp/zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L140-L176), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L142-L175), [entity_template_generator.dart](zorphy/lib/src/cli/generators/entity_template_generator.dart#L220-L247)

## Where to Go Next

Now that you can name what a class IS, see the tooling that turns that declaration into a file in [Scaffolding with the Zorphy CLI and AI Agent MCP Server](4-scaffolding-with-the-zorphy-cli-and-ai-agent-mcp-server). To understand why the archetype alone is sufficient — and what the v2 presets and `generate*` toggles were replaced by — read [Migrating from Freezed and Upgrading from Zorphy v2 to v3](5-migrating-from-freezed-and-upgrading-from-zorphy-v2-to-v3). If you want the generated contract each archetype produces, continue with [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults), then [Sealed Unions, Pattern Matching, and Sibling Morphing](14-sealed-unions-pattern-matching-and-sibling-morphing) and [Replay-Safe Intents and Canonical Intent Digests](15-replay-safe-intents-and-canonical-intent-digests). For the resolution mechanics behind the diagnostic codes, see [The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution).