---
feature: 608-deep-value-equality
branch: fix/deep-value-equality
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 5
planned_at: f21ae8c
updated_at: 5e27e04
suite_baseline: green
---
# Test List — 608: deep value equality for generated collection fields

Behaviour under change: a value whose collection field holds the same CONTENTS
must compare equal and hash equal at every nesting level — including after a
wire codec or a JSON transport rebuilds the collections — because generated
`operator ==`/`hashCode` route those fields through `ZorphyCollections`
(#285, #294). The shallow patch-diff pair (`zorphyCollectionEquals`) is a
separate contract and must NOT change.

## Outer loop: acceptance behaviours

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | Two values whose nested map/list fields hold equal contents compare equal and hash equal | SC-1 | unit | DONE | `zorphy_annotation/test/equality_test.dart` (`ZorphyCollections.equals` / `…hash agrees with equals` groups) |
| A2 | A value survives its own wire round trip: `fromWire(toWire(v)) == v` for a payload carrying a nested map and a list of maps, and `copyWith()` of it stays equal | SC-2 | runtime (production composer) | DONE | `zorphy/test/generation/nested_collection_equality_test.dart` |
| A3 | A `Set` field compares by member content (unordered, deep) and hashes consistently, with unequal membership/length caught in both directions | SC-3 | unit | DONE | `zorphy/test/runtime/equality_evaluated_test.dart` (`sets compare by member content`, `a set of nested collections compares deeply`, `set hashing is unordered…`) |
| A4 | The shallow patch-diff pair keeps its outer-layer semantics, so a nested-instance difference stays a conservative diff op | SC-4 | unit | BASELINE | `zorphy_annotation/test/equality_test.dart` (`nested collections keep shallow identity semantics`) + `zorphy/test/runtime/equality_evaluated_test.dart` (`maps compare keys and values and remain shallow`) |
| A5 | Null and scalar fallbacks are unchanged, including `hash(null) == 0` and the asymmetric-`==` argument order | SC-5 | unit | DONE | `zorphy/test/runtime/equality_evaluated_test.dart` (`scalars and null keep the plain fallback`, `preserves fallback argument order…`) |

## Driven by the change, not by the spec

| behavior | test |
|----------|------|
| Patch algebra and collection patches still record genuinely different collections | `zorphy/test/runtime/patch_algebra_property_test.dart`, `zorphy/test/runtime/nested_and_collection_patch_test.dart` (regression evidence for the deep delegation) |
| The shared tables stay one rule | `zorphy/test/runtime/equality_evaluated_test.dart` (`the shared tables are exactly the documented rule` in the annotation suite) |

## RED evidence

See `tdd/cycle-log.md`: the 3.0.4 reproduction through the public entry point,
and both new suites failing with the delegation reverted to the shallow pair.

## Downstream verification (other repository)

`zuraffa_codegen#145` — `ZfaIdempotencyStorage … across handle close and reopen`
(Jsonl + Sqlite) compared identical-printing records unequal. Verified green
there against `zuraffa_core` `release/dev.7` with this fix
(`dart test test/factories/durable_storage_factory_test.dart` → 2 passing).

## Out of scope

- The `ZfaPersistenceDescriptor` union emission (zorphy 3.0.4 → generated
  surfaces that are not a `dart format` fixed point); tracked separately.
- zorphy 3.0.4's unrelated pre-existing red: `zorphy_annotation`'s
  `annotations_test` ("no archetype declares a codegen toggle parameter").
