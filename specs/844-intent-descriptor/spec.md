---
feature: 844-intent-descriptor
issue: arrrrny/zorphy#844
title: "ZRP-W2: generated ZorphyIntentDescriptor — declared intentName + replaySafe on the descriptor"
status: implemented
labels: [spec, epic, v3.0.0, breaking-change, intent, wire-protocol, descriptor, zfastore, layer-0]
---

# Spec — 844: generated `ZorphyIntentDescriptor`

## Problem

`@ZorphyIntent(replaySafe: bool)` makes the replay-safety decision mandatory at
generation time, and the value is then never read at runtime: a consumer restates
it by hand at `ZfaSupervisor.registerUseCase(intentName:, decodeIntent:,
useCase:, replaySafe:)`. Two declarations of one decision can disagree.

The durable intent NAME had the same problem from the other direction: it was
`intent.runtimeType.toString()`, which is not AOT-stable across obfuscation and
minification and is not a declared wire contract.

## Requirements

- **FR-1** Every `@ZorphyIntent` class — sealed root, abstract intermediate,
  concrete leaf and standalone intent — generates
  `static const ZorphyIntentDescriptor<I> descriptor = _<I>Descriptor._();`.
  Two registry-name exceptions are explicit: a payload that itself declares a
  `descriptor` field moves the registry field to `intentDescriptor`, and a
  payload declaring both `descriptor` and `intentDescriptor` gets neither the
  registry field nor the descriptor class (a static and an instance member
  cannot share a name, so the emitter yields rather than emit an uncompilable
  class).
- **FR-2** `ZorphyIntentDescriptor<I extends ZorphyIntentBase>` exposes
  `intentName`, `replaySafe`, `discriminator` and
  `ZorphyBoundaryResult<I> fromWire(Map<String, Object?> raw)`.
- **FR-3** `@ZorphyIntent` gains the optional `name`; `intentName` defaults to
  the generated CLASS name (the value `runtimeType.toString()` produced on the
  identity path) and follows `name:` when set.
- **FR-4** `descriptor.replaySafe` is the annotation's own resolved decision per
  node, so a leaf that overrides the root's baseline answers its own value.
- **FR-5** `descriptor.discriminator` is the hierarchy's wire key (`'kind'` by
  default). The polymorphic dispatch tag is unchanged: `toWire()` still writes
  `discriminatorValue` (snake_case), so no existing wire payload moves.
- **FR-6** `descriptor.fromWire` forwards to the node's generated static
  `fromWire`, so both seams answer identically for one payload. On a dispatch
  node (the sealed root) both answer `BoundaryErr` for an unknown
  discriminator; a concrete leaf's descriptor forwards to the leaf decoder,
  which validates payload fields only and does not reject an unknown
  discriminator value.
- **FR-7** No identity path needs `runtimeType.toString()`; a release test scans
  the identity sources for it.

## Non-goals (other repos / other issues)

- `ZfaSupervisor.registerUseCase(intentDescriptor:, useCase:)` and retiring
  `runtimeType.toString()` from `ZfaWalJournal.appendIntent` are
  `arrrrny/zuraffa_core` D1; emitting the descriptor-based registration call is
  `zuraffa_codegen` W2/W4. This spec ships the zorphy-side single source of
  truth those consume.

## Acceptance

| ID | Criterion | Evidence |
|----|-----------|----------|
| AC-1 | descriptor on every intent node (a payload `descriptor` moves the registry to `intentDescriptor`; both names taken emits neither); `replaySafe` mirrors the annotation; `intentName` defaults to the class name and is overridable | `test/emission/intent_descriptor_test.dart` |
| AC-2 | descriptor vs entity-style `fromWire` agree on one payload; `BoundaryErr` on an unknown discriminator at a dispatch node (a concrete leaf validates payload fields only) | `test/emission/intent_descriptor_test.dart`, `test/release/wire_capability_matrix_test.dart` (intent descriptor row) |
| AC-3 | no `runtimeType.toString()` on an identity path | `test/release/intent_identity_runtime_type_test.dart` |
| AC-4 | fixture carries a replay-safe and a replay-unsafe intent; new annotation source is 100% mutation-killed | `test/emission/intent_descriptor_test.dart` (example fixture), `zorphy/mutation-scope.xml` entry for `zorphy_intent_descriptor.dart` |

## Note on the issue's "api_summary golden"

No `api_summary` artifact exists in this repository (a whole-tree search for
`api_summary` returns nothing), so there is no golden to update. The
public-surface equivalent here is the annotation-constructor allowlist in
`zorphy_annotation/test/annotations_test.dart` (which pins `ZorphyIntent`'s
declared parameters) plus the emitted-surface assertions above — both updated in
this change.
