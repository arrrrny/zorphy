# TDD Test List — 844 (ZRP-W2): generated `ZorphyIntentDescriptor`

Feature: every `@ZorphyIntent` exposes the replay-safety decision and the wire
name it DECLARED, through a `static const descriptor` a container can read
instead of re-deciding the flag or inferring the name from `runtimeType`.

Traced to arrrrny/zorphy#844 (epic #847, workstream W2).

## Acceptance behaviors → tests

| # | Behavior (acceptance criterion) | Test file | Status |
|---:|---|---|---|
| 1 | `@ZorphyIntent` carries the declared wire name; unset stays unset | `zorphy_annotation/test/zorphy_intent_descriptor_test.dart` | COMPLETE |
| 2 | `ZorphyIntentDescriptor` is `const`-constructible and names exactly the four members a registration site reads | `zorphy_annotation/test/zorphy_intent_descriptor_test.dart` | COMPLETE |
| 3 | The interface's `fromWire` answers a `BoundaryErr` for an unknown discriminator, never a throw | `zorphy_annotation/test/zorphy_intent_descriptor_test.dart` | COMPLETE |
| 4 | Every generated intent node (standalone / sealed root / abstract intermediate / concrete leaf) carries a `static const descriptor`, backed by a `const` `_<Intent>Descriptor` | `zorphy/test/generation/intent_descriptor_test.dart` | COMPLETE |
| 5 | `descriptor.replaySafe == annotation.replaySafe`, and a leaf keeps its OWN decision next to a root's baseline | `zorphy/test/generation/intent_descriptor_test.dart` | COMPLETE |
| 6 | `intentName` defaults to the derived wire name and the declared `name:` overrides it — on the descriptor, the instance getter and `toWire` alike | `zorphy/test/generation/intent_descriptor_test.dart` | COMPLETE |
| 7 | `descriptor.fromWire` and the class's static `fromWire` agree on the same payload (value, digest and verdict) — the descriptor is a seam, not a second decoder | `zorphy/test/generation/intent_descriptor_test.dart` | COMPLETE |
| 8 | A dispatch root returns `BoundaryErr` for an unknown discriminator through BOTH entry points, and decodes a known one with the leaf's own `replaySafe`/`intentName` | `zorphy/test/generation/intent_descriptor_test.dart` | COMPLETE |
| 9 | The emitted intent surface never reads `runtimeType.toString()` on an identity path | `zorphy/test/generation/intent_descriptor_test.dart` | COMPLETE |
| 10 | The existing intent surface is unchanged where it must be (digest, dispatch, constructor optionality) | `zorphy/test/generation/polymorphic_intent_digest_test.dart` | COMPLETE |
| 11 | Real build_runner output carries the descriptor and still analyzes clean | `zorphy/example` (regenerated `v3_archetypes.zorphy.dart`) + CI `build_runner_smoke` | COMPLETE |

## Out of scope, with the reason

| Acceptance criterion from #844 | Why it is not in this change |
|---|---|
| `api_summary` golden updated | The golden tool is issue #807 and is still an OPEN PR (#849), so no golden exists on the default branch to update. The descriptor is a new exported symbol and will appear in the golden when #849 lands. |
| mutation gate 100% on the emitter diff | `zorphy/lib/src/emitters/intent_emitter.dart` is declared in `zorphy/mutation-sweep-backlog.txt` (16 measured mutants, unswept), not in `mutation-scope.xml`. This change touches it but does not raise the backlog budget or add a ghost entry; the ratchet owns the promotion, which is what grades the diff at 100%. The NEW file this change adds (`zorphy_annotation/lib/src/zorphy_intent_descriptor.dart`) IS in the manifest: it is a declaration-only interface, so its mutant count is zero. |
| `zuraffa_core` drops `runtimeType.toString()` from `appendIntent` | A different repository. This change makes the removal POSSIBLE (the descriptor is the seam it reads) and asserts the zorphy side of the contract here. |
| contract-test fixture gains a replay-safe and a non-replay-safe intent | Already present: `zorphy/example/lib/v3_archetypes/v3_archetypes.dart` declares `CartIntent` (false), `AddToCartIntent` (true) and `RemoveFromCartIntent` (false). This change regenerates them with descriptors and analyzes them clean. |
