# TDD Test List — 1272: imported `@ZorphyValue` / `@ZorphyUnion` intent payloads

Backfilled from `tdd/cycle-log.md` (the spec shipped in #1287 without this list,
which the release gate `test/release/tdd_backfill_completeness_test.dart`
requires). Every row below is a behavior the cycle log records RED-then-GREEN;
the failing command and output live in `tdd/cycle-log.md`.

- Source: `zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart` (`_intentEncodability`)
- Source: `zorphy/lib/src/parser/hierarchy_resolver/node_reader_fields.dart` (wire element types)
- Source: `zorphy/lib/src/parser/hierarchy_resolver.dart` (shared `splitTypeArguments`)

## Cycles → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | An imported `@ZorphyValue` / `@ZorphyUnion` (same package and foreign, nullable and inside `List`/`Map`) is an accepted intent payload, round-trips `toWire`/`fromWire` strictly and keeps a deterministic digest | `zorphy/test/generation/issue_1272_imported_intent_fields_test.dart` | DONE |
| 2 | `dynamic`, `List<dynamic>` and `Map<String, dynamic>` are rejected by the resolver exactly like `canonical_json.dart` | `zorphy/test/parser/hierarchy_resolver_test.dart`, `zorphy/test/canonical_json_test.dart` | DONE |
| 3 | An imported payload's wire element type is recorded so the boundary codec emits `.toWire()` / `fromWire(...)` | `zorphy/test/generation/intent_wire_boundary_test.dart`, `zorphy/test/emission/intent_emitter_test.dart` | DONE |
| 4 | The digest stays stable across the imported payload's field set | `zorphy/test/generation/polymorphic_intent_digest_test.dart` | DONE |
| 5 | Layer 0 validation agrees with the resolver on the same payload types | `zorphy/test/validator_test.dart`, `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 6 | The #1287 review findings: top type, trimming, prefix, inherited payload, generic union | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`, `zorphy/test/parser/declared_type_text_test.dart`, `zorphy/test/generation/issue_1272_imported_intent_fields_test.dart` | DONE |
