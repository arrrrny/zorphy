---
title: "@ZorphyIntent"
---

An `@ZorphyIntent` is a replay-safe command/intent envelope: a sealed class
that crosses a trust boundary with a durable identity, so it can be persisted,
replayed and audited. Every intent MUST declare its replay-safety explicitly
— there is no default — because that decision is a semantic one, not a
generator default.

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyIntent(replaySafe: true)
abstract class $TransferFunds {
  String get accountId;
  double get amount;
}
```

The generator emits the concrete `TransferFunds` with its own `toWire` /
`fromWire` (the intent constructor), a `<Name>.descriptor` bound to the intent
name, and the replay metadata. An intent carries no patch surface — patches
belong to entity hierarchies — and its wire form is the intent envelope, not a
plain value.

## replaySafe

`replaySafe` states whether re-applying the intent is side-effect-safe:

- `true` — replaying the intent is idempotent or harmless (e.g. a set, an
  assign). Safe to retry after a boundary failure.
- `false` — replaying it would double-apply (e.g. increment, append). The
  consumer must dedupe on the intent identity before replay.

Leaf subtypes may override the inherited value; the root's decision is the
default the generator records.

## Intent identity and the wire name

The intent's durable identity is its declared wire/identity name
(`descriptor.intentName`). By default that is the generated class name; set a
stable wire name when the intent is persisted and must keep its identity across
refactors. A persisted intent name is a contract — changing it breaks replay
of already-stored intents.

## Patches and deltas

Intents get no `<Name>Patch` and no collection delta: they are envelopes, not
entity hierarchies. Model the state change as an intent that carries the new
state, and let the receiving entity's own patch/delta surface handle the
mutation.

## Cross-library use

An intent declared in one library and consumed in another resolves through the
shared part exactly like any other archetype — the same-library import closure
carries the intent's codec and descriptor.