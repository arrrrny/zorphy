Every Zorphy-generated class carries exactly one pair of wire entry points, `toWire()` and `fromWire(raw)`, and the decode direction is a **trust boundary**: the `Map<String, Object?>` handed over may come from a socket, a platform channel, a WebView bridge, or an MCP tool call, and none of those sources can be trusted to honour the declared shape. The contract this page documents is narrow and absolute — **a malformed payload must never leak a raw `TypeError` or `CastError` to the caller**. Instead the decode answers a closed result, `ZorphyBoundaryResult<T>`, which is either a `BoundaryOk<T>` carrying the value built through the class's trusted constructor, or a `BoundaryErr<T>` carrying the target type name plus one structured `FieldViolation` per offending field, each addressed by an RFC 6901 JSON pointer. This page covers the runtime result algebra in `zorphy_annotation`, the emitter that produces the codecs, the two policy knobs threaded through every generated signature (`ZorphyWireMode` and `maxDepth`), and the sibling patch-envelope codec that reuses the same result type.

Sources: [boundary.dart](zorphy_annotation/lib/src/boundary.dart#L1-L22), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L1-L52)

## The Closed Result Algebra

`ZorphyBoundaryResult<T>` is a `sealed class` with exactly two variants, and that sealedness is load-bearing rather than decorative: it makes a `switch` over a decode outcome exhaustive, and it makes the `isOk` getter safe because no third variant can ever masquerade as a success. The base class exposes four consumption shapes — `isOk`, `valueOrNull`, `fold`, and `getOrThrow` — so a caller can pick between a nullable probe, a total two-branch bridge, or a fail-fast unwrap without ever touching a cast. `fold<R>` is the shape the generated code itself uses to re-type a leaf's result onto a hierarchy root's contract, and `getOrThrow` is the fail-fast path that throws a `StateError` whose message names the target type, the violation count, and every offending pointer with its expected/actual pair, so a boundary failure is diagnosable from a log line alone.

Both variants implement value equality, and both add a `runtimeType` check to it for a reason that is easy to miss: `is BoundaryOk<T>` is directional under Dart's covariant generics, so without that check `BoundaryOk<num>(1) == BoundaryOk<int>(1)` would be `true` in one operand order and `false` in the other. The `runtimeType` guard makes equality symmetric across type arguments, which is what lets a decoded error be used as a map key or diffed. `BoundaryOk` delegates to `T`'s own `==` (so a collection-typed payload compares by identity — deep comparison of an arbitrary payload stays the caller's choice), while `BoundaryErr` compares `targetType` plus a `ListEquality` over its violations.

Sources: [boundary.dart](zorphy_annotation/lib/src/boundary.dart#L22-L148), [boundary_result_test.dart](zorphy/test/runtime/boundary_result_evaluated_test.dart#L70-L147)

| Member | On `BoundaryOk<T>` | On `BoundaryErr<T>` |
| --- | --- | --- |
| `isOk` | `true` | `false` |
| `valueOrNull` | the decoded value (may itself be `null` for a nullable `T`) | `null` |
| `fold(onOk, onErr)` | `onOk(value)` | `onErr(error)` |
| `getOrThrow()` | the value | throws `StateError` describing type, count, pointers |
| Equality basis | `runtimeType` + `value` | `runtimeType` + `targetType` + ordered `violations` |

Sources: [boundary.dart](zorphy_annotation/lib/src/boundary.dart#L30-L57), [boundary_result_test.dart](zorphy_annotation/test/boundary_result_test.dart#L5-L46)

## Anatomy of a FieldViolation

A `FieldViolation` is the atomic unit of boundary diagnostics and carries four fields: `path` (a JSON-pointer-style address such as `/items/2/price`), `expected` (the type or shape the field declared), `actual` (a short bounded description of what arrived), and an optional machine-readable `code`. The `path` is **not** guaranteed to be a strict RFC 6901 pointer for every case: the entity codec emits bracket notation for a malformed list element (e.g. `/items[2]`), which an RFC 6901 consumer cannot use to locate the element. The `code` is `null` for a plain shape mismatch — the expected/actual pair already describes it — and non-null only for **decode policy** violations, of which there are exactly two: `'unknown_field'` produced by a strict-mode decode meeting an undeclared key, and `'max_depth_exceeded'` produced when the decode hits the recursion bound. An **encode** depth failure is different: `toWire()` exceeding `maxDepth` throws a `StateError` containing `max_depth_exceeded` rather than returning a `FieldViolation`, so a caller cannot branch on a `code` field for encode failures. That split is what lets a caller branch on the decode cause without parsing prose. The `actual` string is deliberately clipped at 60 characters with an ellipsis — but that clip applies only to `actual`, not the whole diagnostic: an unknown key can make `path` long, and `getOrThrow()` includes that path in its error message, so a hostile payload can still stretch a log line.

Sources: [boundary.dart](zorphy_annotation/lib/src/boundary.dart#L150-L193), [patch_wire.dart](zorphy_annotation/lib/src/patch_wire.dart#L78-L84)

## Emitter Architecture: Dispatch Nodes and Leaves

The codecs are produced by `BoundaryCodecEmitter`, which is `package:code_builder` specs only — no `StringBuffer`, no `generate*` toggle, no preset — and it consumes a resolved `ZorphyNodeIr` plus a `Map<String, List<BoundaryField>>` keyed by the node's `$`-prefixed class name, because the IR deliberately carries no field data. The emitter splits every hierarchy node into one of two roles. A **dispatch node** (a sealed root or an abstract intermediate) reads `raw[discriminatorKey]`, switches over the tags of the concrete leaves *below* it, and delegates to the matching leaf's own `fromWire`, re-typing the leaf's result onto the root's contract through `fold` so a caller holding `BoundaryOk<Notification>` can own an `OrderNotification` without knowing which leaf answered. A **leaf** decodes its own fields and constructs through the trusted constructor, `fromTrusted` by default, and its `toWire` stamps `discriminatorKey: discriminatorValue` automatically so a round trip dispatches back to the same leaf.

The diagram below shows the two roles and the direction each violation set travels: leaves accumulate violations locally and bail before construction, dispatch nodes forward a leaf's violations unchanged, and nested field decodes re-path a child's violations under the parent's pointer.

```mermaid
graph TD
    RAW["raw: Map&lt;String, Object?&gt;"] --> ROOT["Dispatch node fromWire<br/>reads raw[discriminatorKey]"]
    ROOT -->|"case 'order'"| LEAF["OrderNotification.fromWire<br/>depth: depth (no level consumed)"]
    ROOT -->|"case 'price_drop'"| LEAF2["PriceDropNotification.fromWire"]
    ROOT -->|"missing / unknown tag"| ERR["BoundaryErr at /kind<br/>expected: String (one of: order, price_drop)"]
    LEAF --> READ["Per-field is-tests<br/>violations accumulate"]
    LEAF2 --> READ
    READ -->|"nested node / list / map"| NEST["Child.fromWire<br/>violations re-pathed via _boundaryPrefix"]
    NEST --> READ
    READ -->|"violations.isNotEmpty"| BAIL["BoundaryErr(targetType, violations)"]
    READ -->|"no violations"| OK["BoundaryOk(fromTrusted(...))"]
    LEAF -->|"fold re-types"| ROOT
```

Sources: [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L574-L671), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L675-L757)

Neither direction throws for an unknown subtype. A missing or unknown discriminator answers a `BoundaryErr` with one violation at `/<discriminatorKey>`, and the encode side of a dispatch node **encodes** an unhandled runtime type as `{discriminatorKey: '$runtimeType'}` rather than throwing `UnsupportedError` — the symmetry is deliberate, and the golden layer asserts the absence of `UnsupportedError` in the emitted source.

Sources: [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L620-L670), [boundary_codec_golden_test.dart](zorphy/test/golden/boundary_codec_golden_test.dart#L172-L194)

## Field Classification: The `_Shape` Vocabulary

Every declared field is classified into one of seven shapes, and that classification is the single decision that determines both the decode statements and the encode expression. A **scalar** gets one reified `is` test, which is total for every type and throws for none; **number** widens a JSON integer to `double` because a JSON hop spells `1.0` as `1`; **dateTime** accepts an ISO-8601 string; **enumValue** encodes `.name` and decodes by name through `ZorphyPatchWire.enumByName`, so a wire string resolves to a constant instead of recording a type violation; **list** and **map** decode element-wise or entry-wise, because a decoded `List<dynamic>` is never a `List<T>` whatever its elements are; **node** recurses through the nested class's own `fromWire`; and **typeParam** routes through a caller-supplied codec parameter instead of a reified test, since a type variable's bound cannot be named at the call site.

Collection element types are classified separately from the field itself, which is why `BoundaryField` carries `enumElementTypes` alongside `isEnum`: a collection's own `type.element` is the collection class, so `List<AccountTier>` would otherwise fall through to scalar and the element-level enum branches would be dead code. The analyzer-resolved IR computes that set by walking type arguments recursively, so `List<List<AccountTier>>` does not lose the inner enum either.

Sources: [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L110-L144), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L1353-L1429), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L441-L460)

| Shape | Decode | Encode | Selected when |
| --- | --- | --- | --- |
| `scalar` | `_boundaryAs<T>` (`is` test) | identity | anything not matched below |
| `number` | `_boundaryDouble` (int widens) | `.toDouble()` for `num` | `double`, and `num` when widening is on |
| `dateTime` | `_boundaryDateTime` (ISO-8601) | `.toIso8601String()` | `DateTime` |
| `enumValue` | `ZorphyPatchWire.enumByName` | `.name` | analyzer-proven enum, incl. collection elements |
| `list` / `map` | element-/entry-wise loop | `.map(...).toList()` / `.map(...)` | `List<...>` / `Map<...>` |
| `node` | `<Base>.fromWire(...)`, violations re-pathed | `value.toWire(...)` | type name is a known hierarchy node |
| `typeParam` | caller's `decodeT(...)` | caller's `encodeT(value)` | type parameter of the enclosing generic |

Sources: [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L862-L918), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L1244-L1321)

Two nullability subtleties are handled explicitly rather than left to chance. An **absent nullable field** is legal, so the decode is wrapped in `if (raw_field != null)` and a missing key never manufactures a violation. A **nullable or `dynamic` collection element** must be *kept* rather than skipped by the decode guard, because `['a', null]` decoding to `['a']` silently changes an intent's digest across `fromWire(intent.toWire())`; the emitter short-circuits a genuine `null` before calling any helper so it records no violation.

Sources: [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L795-L807), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L1108-L1129)

## Policy Knobs: `ZorphyWireMode` and `maxDepth`

Two optional named parameters appear on every generated `fromWire`, both defaulted to their pre-guard values so existing call sites keep type-checking. `mode` is a `ZorphyWireMode` defaulting to `tolerant`, which ignores an additive unknown key — the right policy for an external API consumer crossing a rolling schema upgrade. `strict` instead rejects any key the target type does not declare with a `code: 'unknown_field'` violation at an RFC 6901-escaped pointer, which is the right policy at an AI/MCP tool boundary where a silently dropped key would hide a contract drift. The declared set a strict decode accepts includes the discriminator for a leaf in a hierarchy, since `toWire` stamps it and a round trip must accept it back.

`depth` and `maxDepth` bound recursion in **both** directions, defaulting to `0` and `64`. The decode guard bails *before* reading any field, returning a `max_depth_exceeded` violation instead of overflowing the isolate; the encode guard throws a structured `StateError` naming the same code, because a codec that decodes with a bound but encodes unbounded still overflows on the way out. Two design decisions make the bound honest: dispatch consumes **no** structural depth (selecting a leaf traverses no field, so charging a level would reject a flat polymorphic payload at `maxDepth: 0`), and a generic codec's decoder/encoder parameters carry `mode`, `depth` and `maxDepth` as part of their function type, so a recursive generic cannot re-enter at depth 0 in tolerant mode and silently discard the guard.

Sources: [zorphy_wire_mode.dart](zorphy_annotation/lib/src/zorphy_wire_mode.dart#L1-L26), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L238-L290), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L688-L728), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L1143-L1153)

| Parameter | Default | Effect | Violation / throw |
| --- | --- | --- | --- |
| `mode: ZorphyWireMode.tolerant` | yes | additive unknown keys ignored | none |
| `mode: ZorphyWireMode.strict` | no | undeclared keys rejected | `code: 'unknown_field'` at escaped pointer |
| `depth` / `maxDepth` (decode) | `0` / `64` | recursion bound | `code: 'max_depth_exceeded'` |
| `depth` / `maxDepth` (encode) | `0` / emitter's bound | same bound outward | `StateError('max_depth_exceeded: …')` |

Sources: [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L241-L263), [wire_mode_and_max_depth_test.dart](zorphy/test/enterprise/wire_mode_and_max_depth_test.dart#L137-L187)

## Library-Level Helpers and Composition

The emitted codecs call seven library-level helpers — `_boundaryDescribe`, `_boundaryPrefix`, `_boundaryAs`, `_boundaryObject`, `_boundaryList`, `_boundaryDouble`, `_boundaryDateTime` — each of which is total: a wrong shape yields a `FieldViolation` (or `null`), never a thrown cast. They must be emitted **once per library**, and the composer emits only the subset the library's field shapes actually reference, computed with the same classification the codecs were built with so the two can never drift apart; an unreferenced helper would be an `unused_element` warning in the consumer's analysis. Helper selection also has to know which classes disable numeric widening, or a library whose only numeric field belongs to an intent would omit `_boundaryAs` and fail to compile.

Sources: [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L462-L547), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L347-L379)

`ArchetypeComposer` wires the emitter in with `maxDepth: 64` so both halves always agree, builds each node's payload as own-plus-inherited fields with the first declaration of a name winning (a leaf decodes every field its `fromTrusted` constructor takes), and yields the user's own `fromJson`/`toJson` members precedence over the generated compat aliases. Those aliases are emitted only where a zero-arg shape typechecks — a generic node's `toWire` is codec-parameterized, so the alias is skipped and `fromJson`/`toJson` return `null` for it — and `fromJson` aliases the strict validating `fromWire`, never `fromTrusted`, so the trust boundary is unchanged by the ecosystem-compat name.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L177-L181), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L680-L706), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L392-L460)

The intent surface reuses the same emitter with two overrides that its replay contract owns: `trustedConstructor: null` (intents construct through their plain named-parameter constructor and carry no `fromTrusted`) and `widenNumbers: false` (`ZorphyIntentDigest` keeps the int `2` and the double `2.0` distinct, so widening would change the digest across a wire round trip). A `double` field still widens in that configuration, because only a JSON hop delivers an `int` where a `double` was written.

Sources: [intent_emitter.dart](zorphy/lib/src/emitters/intent_emitter.dart#L147-L190), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L168-L195)

## The Patch Envelope Codec

A patch crosses a process boundary too, so its wire form is decoded at the same kind of trust boundary and reuses `ZorphyBoundaryResult` unchanged. A polymorphic patch travels as an **envelope** — `entityType`, `patchKind`, `principalKey`, and `ops`, where `ops` is the patch's own `toWire()` map with unchanged fields absent — so a receiver knows which patch class to build before reading a single field. `ZorphyPatchWire` supplies the field-level primitives the generated patch `fromWire` calls, and every member is total in the same sense: `as<T>`, `asNum`, `asDouble`, `asDateTime`, `enumByName`, `asObject`, `listDelta`, `mapDelta`.

Three invariants on that path are worth naming because each closes a real corruption channel. A **delta is all-or-nothing**: a list or map delta decodes in full or not at all, since a patch that quietly loses an operation is data loss nobody sees. A **missing member and an explicit `null` differ**: `requireMember` distinguishes a nullable field's legitimate clear (`{'value': null}`) from a corrupt descriptor (`{'op': 'set'}` with no `value`). And **envelope keys are reserved at generation time**: a field literally named `ops`, `patchKind`, `entityType` or `principalKey` would be misread as metadata by `opsOf`, so the emitter refuses it rather than shipping a wire format with a silent ambiguity. A related refinement keeps a literal map that happens to contain an `op` key always a literal map — the explicit-set spelling is a `PatchWireSet` wrapper, never a bare map.

Sources: [patch_wire.dart](zorphy_annotation/lib/src/patch_wire.dart#L1-L73), [patch_wire.dart](zorphy_annotation/lib/src/patch_wire.dart#L243-L332), [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L1489-L1508)

Violation pointers on the patch path carry the envelope prefix when the payload is an envelope and no prefix for a bare `toWire()` map, so a violation always names a pointer the caller can actually see in what it sent. The root patch's `fromWire` validates `patchKind` against the emitted kinds only, validates `entityType` against the whole hierarchy, and applies unknown-key validation to the shared kind as well — an early return there used to let a shared envelope silently discard an op it could not express.

Sources: [patch_wire.dart](zorphy_annotation/lib/src/patch_wire.dart#L310-L319), [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L1128-L1228), [polymorphic_patch_wire_test.dart](zorphy/test/runtime/polymorphic_patch_wire_test.dart#L222-L241)

## Verification and Drift Gates

The contract is pinned at two layers. The **golden** layer asserts the shape of the emitted source — dispatch on `raw['kind']`, `fold<ZorphyBoundaryResult<Notification>>`, `BoundaryOk<Notification>(value)`, the `_boundaryPrefix(error.violations, '/data')` re-path, the generic decoder's function type — while the **runtime** layer composes a complete tiny program with the emitter's real output spliced into real classes and executes it against corrupt maps, which is the only way to prove "zero uncaught `TypeError` across arbitrary corrupt input". A third gate, the wire-capability matrix, tabulates every field kind against all three consumption paths (boundary codec, patch envelope, mock seeder) and derives its recognized-kind set from the emitters' own `classifiedKinds` constants, so adding a classifier branch without a matrix row fails a completeness test instead of drifting silently.

Sources: [boundary_codec_golden_test.dart](zorphy/test/golden/boundary_codec_golden_test.dart#L1-L21), [hierarchical_from_wire_test.dart](zorphy/test/generation/hierarchical_from_wire_test.dart#L1-L24), [wire_kind.dart](zorphy/lib/src/emission/wire_kind.dart#L1-L71)

Two further seams close the loop between generation and consumption. `<Name>WireFixtures.corruptMaps()` emits one wrong-typed or missing-key payload per required field across every concrete leaf, and emits discriminator corruption only for a dispatch node — the same split the codec makes — so a "100% of `corruptMaps` return `BoundaryErr`" gate is actually true. And the v3 codemod appends `.getOrThrow()` wherever a migrated `fromJson` call's result is consumed as a value, because `fromWire` returns a `ZorphyBoundaryResult<T>` rather than a `T`.

Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L847-L943), [v3_codemod.dart](zorphy/lib/src/migration/v3_codemod.dart#L428-L462)

## Where to Go Next

The codec is one of three wire-adjacent surfaces. For the patch algebra the envelope carries, read [The Nested Patch Algebra: Diff, Apply, Compose, Invert, and Three-Way Sync](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync); for the sealed-union dispatch and sibling morphing that the discriminator drives, read [Sealed Unions, Pattern Matching, and Sibling Morphing](14-sealed-unions-pattern-matching-and-sibling-morphing); and for the replay contract that forces the intent codec's no-widening configuration, read [Replay-Safe Intents and Canonical Intent Digests](15-replay-safe-intents-and-canonical-intent-digests). The pointers used in violations are resolved in-process by [Typed Lenses and JSON Pointer Path Resolution](17-typed-lenses-and-json-pointer-path-resolution), but that resolution is **limited**: it cannot descend into collections or nullable nested fields, so callers cannot rely on it to resolve every violation path. The gates that keep all three emitters honest are detailed in [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix).