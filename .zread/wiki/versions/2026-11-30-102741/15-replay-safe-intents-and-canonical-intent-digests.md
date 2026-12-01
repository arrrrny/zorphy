An intent is the one archetype family in Zorphy whose payload is designed to cross a trust boundary and be **replayed** — delivered more than once, possibly out of order, possibly by an untrusted sender. That threat model imposes two guarantees the other archetypes do not need: a receiver must be able to decide *whether* replaying a payload is side-effect-safe, and it must be able to detect *whether* a payload has been altered. Zorphy satisfies both by generating, for every `@ZorphyIntent` node, an explicit `replaySafe` decision, a stable wire name (`intentName`), and a **canonical intent digest** — a SHA-256 hash over a deterministically-serialized form of the intent's meaning. This page explains how those three surfaces are resolved, validated at generation time, emitted, and preserved across a wire round trip.

The digest is an **unkeyed** SHA-256: it detects any difference between the received payload and an expected digest, but only when the receiver compares against an expected digest obtained from a trusted source. It does **not** authenticate the sender or prove who created the payload — a sender that can produce the canonical form can also produce a matching digest for a modified payload. A receiver that needs sender authentication must use an authenticated mechanism, such as a signature or a keyed MAC with a secret the sender does not expose to untrusted parties.

Sources: [intent.dart](zorphy_annotation/lib/src/intent.dart#L1-L16), [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L1-L11)

## The Replay Contract and the Three Generated Surfaces

The design premise is stated at the top of the digest library: an intent's identity "must be a pure function of its MEANING: the intent name plus its canonical field values, and nothing else," so that two nodes carrying the same name and field values "produce the same digest on every host, in every process, on every run — that is what makes a replay detectable." Everything the emitter generates for an intent serves that single sentence. The `replaySafe` getter answers the *policy* question (is re-execution harmless?), the `intentName` getter answers the *identity* question (which command is this?), and `intentDigest()` answers the *integrity* question (has this payload been altered since it was signed?). The diagram below shows how a single resolved hierarchy node fans out into these surfaces, all of which the `IntentEmitter` produces as `package:code_builder` specs.

```mermaid
graph TD
    A["@ZorphyIntent node<br/>(resolved ZorphyNodeIr)"] --> B["replaySafe getter<br/>bool, per-leaf decision"]
    A --> C["intentName getter<br/>snake_case wire tag"]
    A --> D["toWire()<br/>discriminator + payload"]
    A --> E["intentDigest()<br/>SHA-256 of canonical JSON"]
    A --> F["fromWire()<br/>validated boundary decode"]
    E --> G["ZorphyIntentDigest.compute<br/>canonicalJson + sha256"]
    D --> H["shared encode seam<br/>enum → name"]
    E --> H
    F --> I["BoundaryCodecEmitter<br/>widenNumbers: false"]
```

The emitter assembles exactly these members for every class it writes — a `fromWire`, `intentName`, `replaySafe`, `toWire`, and `intentDigest` method — attached to a class that is concrete for a leaf and abstract (or `sealed`) for a node with subtypes. Instantiability is derived from the *subtree*, not the declaration keyword, because Zorphy's `$`-prefix convention means the hand-written `abstract class $InspectProductIntent` is only the declaration the generated concrete class is built from.

Sources: [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L99-L145), [intent.dart](zorphy_annotation/lib/src/intent.dart#L1-L16)

## The `replaySafe` Decision: Required, Inherited, and Overridable

Replay-safety is not a global toggle — it is a **required** annotation argument with no default, forcing every intent author to make the decision explicit. The annotation declares `replaySafe` as a `required bool`, and the doc is unambiguous: "there is no default, so every intent must make the replay-safety decision explicit. Leaf subtypes may override it." This makes the common case safe by construction: a sealed root sets a conservative baseline (for example `replaySafe: false` on `$ProductIntent`), and an individual leaf that is genuinely idempotent (for example `$InspectProductIntent` with `replaySafe: true`) says so in its own annotation.

Resolution walks the hierarchy top-down, threading the inherited value downward and letting a node's own declaration win when present. The rule is precise: `replaySafe = node.replaySafe ?? inheritedReplaySafe` for intent nodes, and `null` for every other archetype. The generated getter then reads the node's *own* resolved decision, so a leaf that overrides the root reports its override in its own class body rather than inheriting a value that would silently contradict its annotation.

| Scenario | Root annotation | Leaf annotation | Generated `replaySafe` |
|---|---|---|---|
| Conservative default | `replaySafe: false` | (none) | `false` on every node |
| Idempotent leaf override | `replaySafe: false` | `replaySafe: true` | `true` on the leaf, `false` elsewhere |
| Standalone intent | `replaySafe: true` | — | `true` |

Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L67-L86), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L590-L592), [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L229-L239)

## Canonical JSON: The Deterministic Substrate

The digest is only as trustworthy as the serialization beneath it, so `ZorphyIntentDigest` defines a deliberately narrow canonical form and rejects anything outside it. The canonicalizer is a hand-written recursive function — not `jsonEncode` — because `jsonEncode` does not sort map keys and would let iteration order leak into the hash. The rules are: object keys are sorted byte-wise on their UTF-8 form; strings are JSON-escaped; integers keep their plain form; doubles keep their **shortest round-trip form** (so the int `2` and the double `2.0` never collide); and `true`/`false`/`null` are their JSON literals. Non-finite doubles, non-String map keys, and non-JSON-encodable values all throw `ArgumentError` with a documented message rather than producing an unstable hash.

The following table summarizes how each value category is canonicalized, drawn directly from the runtime evaluation tests that pin the exact output bytes.

| Value | Canonical form | Guard / note |
|---|---|---|
| `null` | `null` | distinct from an absent key |
| `bool` | `true` / `false` | distinct from the string `"true"` |
| `int` `2` | `2` | never equals double `2.0` |
| `double` `2.0` | `2.0` | keeps `.0`; `1e21` → `1e+21` |
| `String` | JSON-escaped | quotes, backslashes, newlines escaped |
| `Map<String,_>` | keys sorted recursively | non-String key throws |
| `List<_>` | order preserved | list order is significant |
| non-finite double | — | throws "must be finite" |
| `DateTime`, `Object`, `Set` | — | throws "must be JSON-encodable" |

Sources: [intent.dart](zorphy_annotation/lib/src/intent.dart#L45-L101), [intent_digest_evaluated_test.dart](zorphy/test/runtime/intent_digest_evaluated_test.dart#L5-L131)

## Computing the Digest: `intentName` Plus Canonical Fields

The public entry point is `ZorphyIntentDigest.compute(intentName, fields)`, which is `sha256.convert(utf8.encode(canonicalJson(intentName, fields)))`. Crucially, the canonical payload wraps the name and fields together as `{'intentName': ..., 'fields': ...}`, so the intent name is folded into the hash *inside* the digest function. This is why the generated `intentDigest()` method passes only the field map (minus the wire discriminator) — the discriminator key cannot change a digest by being renamed, and two intents with identical `productId` values but different names (`delete_product` vs `inspect_product`) can never collide.

The generated method reads each field through the **same encode seam** as `toWire`, passing `recursion: ''` because there is no `depth` local in `intentDigest`. This matters for enum fields: reading a raw `Enum` instance would throw inside `_canonicalJson`, so an enum field is written as its `.name` on both the wire and digest sides. The result is a 64-character lowercase hex string, verified against a known SHA-256 vector in the test suite and asserted to be independent of map iteration order at every nesting depth.

```mermaid
graph LR
    A["intentDigest()"] --> B["intentName<br/>(discriminatorValue)"]
    A --> C["field map<br/>via wireExpression seam"]
    C --> D["enum → .name"]
    B --> E["ZorphyIntentDigest.compute"]
    C --> E
    D --> E
    E --> F["canonicalJson<br/>(sorted keys)"]
    F --> G["utf8 → sha256 → hex"]
```

Sources: [intent.dart](zorphy_annotation/lib/src/intent.dart#L28-L43), [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L300-L327), [intent_digest_evaluated_test.dart](zorphy/test/runtime/intent_digest_evaluated_test.dart#L133-L199)

## Generation-Time Gates: E004 and E005

Because a non-canonical field would only throw at replay time — the worst possible moment — the resolver rejects such intents at **generation**. Two diagnostics enforce this. `ZORPHY_E004` fires when any assembled payload field's **type** has no canonical JSON form; the check `_hasCanonicalJsonForm` is a conservative allowlist (`bool`, `int`, `double`, `num`, `String`, `Object`, `dynamic`, `Map`, `List`, `Iterable`), so `DateTime` and custom classes are rejected rather than trusted. However, generation does **not** inspect the *contents* of `Object`, `dynamic`, `Map`, `List`, or `Iterable` fields — a non-canonical value nested inside one of these passes generation, and `intentDigest()` then throws an `ArgumentError` at runtime when it reaches `ZorphyIntentDigest`. `ZORPHY_E005` fires when a payload field is named after the hierarchy's `discriminatorKey`, which would let the wire tag collide with a field and lose the intent name from `toWire()`. A third guard, `ZORPHY_E003`, rejects two nodes sharing a `discriminatorValue`, ensuring the wire tag uniquely identifies a leaf.

The payload the check inspects is assembled with the *same* nearest-first walk the emitter uses — the node's own fields, then each ancestor's, first declaration of a name winning — so the validation sees exactly the fields the emitted `toWire`/`intentDigest` will reference. There is no gap between what is checked and what is generated.

| Code | Trigger | Consequence if unguarded |
|---|---|---|
| `ZORPHY_E003` | duplicate `discriminatorValue` in a hierarchy | ambiguous dispatch |
| `ZORPHY_E004` | field type has no canonical JSON form | `intentDigest()` throws at replay |
| `ZORPHY_E005` | field named after `discriminatorKey` | wire tag lost from `toWire()` |

Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L826-L905), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L54-L65), [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L329-L341)

## Wire Round-Trip and Digest Stability

Since issue #232, an intent is not a write-only envelope: it decodes through a validated `fromWire` built on the shared `BoundaryCodecEmitter`, configured with two decisions that exist *because* of the replay contract. `trustedConstructor: null` means intents construct through their plain named-parameter constructor (they carry no `fromTrusted` zero-copy path), and `widenNumbers: false` means a `num` field decodes **value-exact** — if it widened an int to a double, the digest would change across `fromWire(intent.toWire())` and the round trip would silently break replay verification. The `toWire` and `fromWire` signatures both carry `depth`/`maxDepth: 64` bounds so an intent embedded in an entity's field encodes and decodes under the same recursion limit as the entity codec.

The acceptance gate proves the whole chain holds: every leaf round-trips through `fromWire(intent.toWire())` with its `replaySafe`, `intentName`, and `intentDigest()` preserved; the sealed root dispatches on the discriminator and re-types the leaf onto the root's contract; a missing or unknown discriminator yields a `BoundaryErr` with the exact `/kind` path rather than a thrown error; and the deterministic `<Intent>MockData` seeds produce identical digests across repeated calls. The composer is careful to keep its codec loop *closed* to intent roots — the `IntentEmitter` emits the intent classes and their `fromWire` itself, so a second class emitter would duplicate every intent class — while still handing the codec the intent *names* as known nodes so an intent-typed entity field routes through the intent's own boundary surface.

Sources: [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L147-L180), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L40-L47), [intent_wire_boundary_test.dart](zorphy/test/generation/intent_wire_boundary_test.dart#L185-L396)

## Where This Fits

The intent surface is the command-and-replay corner of Zorphy's generated contracts; it is deliberately adjacent to, but distinct from, the trust-boundary codecs covered in [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult) — intents reuse that codec but disable numeric widening and the trusted constructor. The sealed-root dispatch and exhaustive `switch` behavior it relies on is the same machinery described in [Sealed Unions, Pattern Matching, and Sibling Morphing](14-sealed-unions-pattern-matching-and-sibling-morphing), and the deterministic `<Intent>MockData`/`WireFixtures` it emits are the intent-specific slice of [Mock Data Seeding and Compile-Time Diagnostic Gates](18-mock-data-seeding-and-compile-time-diagnostic-gates). To see how the `IntentEmitter` is folded into the shared part alongside the other archetype emitters, continue to [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition).