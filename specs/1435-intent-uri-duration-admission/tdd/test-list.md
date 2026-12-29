---
feature: 1435-intent-uri-duration-admission
loop: outside-in
spec_criteria: 3
suite_baseline: green
---
# Test List — 1435: admit `Uri`/`Duration` in the intent encodability gates

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `@ZorroIntent` fields typed `Uri`, `Uri?`, `Duration`, `Duration?`, `List<Uri>` and `Map<String, Duration>` are admitted with zero `ZORPHY_E004` | #1435 | unit | DONE | `zorphy/test/validator/archetype_validator_test.dart` |
| R2 | both Layer-0 gates agree: the validator's `canonicalJsonTypeNames` and the resolver's `_intentEncodability` admit `Duration`/`Uri` and keep `DateTime` | #1435 | unit | DONE | `zorphy/test/validator/archetype_validator_test.dart`, `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` |
| R3 | negative controls: a `dynamic`-typed field and a raw `@ZorroEntity` still emit `ZORPHY_E004` | #1435 | unit | DONE | `zorphy/test/validator/archetype_validator_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the admission does not over-open: `dynamic` still fails the canonical-JSON allowlist | #1435 | unit | DONE | `zorphy/test/validator/archetype_validator_test.dart` |
| N2 | the resolver's top type and map arguments agree with `canonical_json` and a raw collection stays rejected on both gates | #1435 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` |
| N3 | boundary codecs for the admitted `Duration`/`Uri` shapes stay unchanged (`_Shape.duration` / `_Shape.uri`) | #1435 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter_test.dart`, `zorphy/test/emission/boundary_codec_emitter/encode_test.dart`, `zorphy/test/release/wire_capability_matrix_test.dart` |
