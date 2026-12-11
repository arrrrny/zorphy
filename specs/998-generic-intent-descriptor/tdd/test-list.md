# TDD Test List — 998: a generic `@ZorphyIntent` leaf decodes through its descriptor

Feature: a generic `@ZorphyIntent` leaf was second-class on every path that
decodes through `ZorphyIntentDescriptor` (the WAL's `appendIntent`, a
bootstrap, a link frame): its descriptor failed closed with an
`UnsupportedError` because the interface had no slot for the per-parameter
decoders the leaf's generated static takes (ZRP-009, #272).

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A generic intent decodes through `descriptorFor<T>(...)` and round-trips `toWire` | `zorphy/test/emitters/intent_emitter_test.dart`, `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |
| 2 | A decode with a missing decoder answers `BoundaryErr`, naming the type parameter | `zorphy/test/emitters/intent_emitter_test.dart`, `zorphy/test/runtime/intent_descriptor_generic_test.dart` | DONE |
| 3 | A generic leaf under a sealed root routes through the root's `fromWireWith` by discriminator | `zorphy/test/emitters/intent_emitter_test.dart`, `zorphy/test/runtime/intent_emitter_evaluated_test.dart` | DONE |
| 4 | The wire matrix has a generic-intent row and the contract fixture a generic intent leaf | `zorphy/test/release/wire_capability_matrix_test.dart`, `zorphy/example/lib/v3_archetypes/v3_archetypes.dart` | DONE |
| 5 | `api_summary` golden carries `fromWireWith` | `zorphy/api.txt` | DONE |
| 6 | Mutation gate kills 100% of the emitter's mutants | `scripts/mutation_gate.sh` on `zorphy/lib/src/emitters/intent_emitter.dart` (74/74, Quality A) | DONE |
| 7 | Nullable `T?` and `List<T>` payloads decode (null passes through, list element-wise) and round-trip | `zorphy/test/emitters/intent_emitter_test.dart` | DONE |
| 8 | The static registry field keeps the type argument at its bound, and a bounded parameter reads its bound from the declaration | `zorphy/test/runtime/intent_descriptor_generic_test.dart` | DONE |
| 9 | The intent identity path stays `runtimeType`-free | `zorphy/test/release/intent_identity_runtime_type_test.dart` | DONE |

## Not covered by a test, and why

- `T`-typed *fields* in the shared example fixture: ZORPHY_E004 rejects a bare
  type parameter as an intent field type, so the fixture's generic leaf carries
  the parameter through a non-generic payload and the generic payload shapes
  are exercised by the emitter tests that build the IR directly.
