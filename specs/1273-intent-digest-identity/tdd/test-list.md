# TDD Test List — 1273: identity-field scoping / digest exclusion on `@ZorphyIntent`

Every row below is a behavior the cycle log records RED-then-GREEN; the failing
command and output live in `tdd/cycle-log.md`.

- Source: `zorphy_annotation/lib/src/zorphy_field.dart` (`ZorphyField.includeInDigest`)
- Source: `zorphy_annotation/lib/src/archetypes.dart` (`ZorphyIntent.identity`)
- Source: `zorphy/lib/src/parser/archetype_parser.dart` (`ArchetypeDeclaration.identityFields`)
- Source: `zorphy/lib/src/parser/polymorphic_ir/field_ir.dart` (`ZorphyFieldIr.includeInDigest`)
- Source: `zorphy/lib/src/parser/polymorphic_ir/node_ir.dart` (`ZorphyNodeIr.identityFields`, `digests`)
- Source: `zorphy/lib/src/parser/hierarchy_resolver/resolve_phases.dart` (identity inheritance)
- Source: `zorphy/lib/src/parser/hierarchy_resolver/resolver_graph_checks.dart` (E009/E010)
- Source: `zorphy/lib/src/emission/intent_emitter/payload_helpers.dart` (`_digestEntries`)

## Cycles → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | `ZorphyField.includeInDigest` defaults to `true`, is declarable, and survives `asObject` | `zorphy_annotation/test/zorphy_field_test.dart` › `includeInDigest is declarable and defaults to true` / `asObject preserves …` | DONE |
| 2 | `ZorphyIntent.identity` is absent by default and declarable as symbols | `zorphy_annotation/test/archetypes_test.dart` › `@ZorphyIntent identity` group | DONE |
| 3 | `includeInDigest: false` removes the field from the digest map only (the `toWire` payload keeps it) | `zorphy/test/emission/intent_emitter/payload_helpers_test.dart` › `includeInDigest: false drops the field from the digest only` | DONE |
| 4 | `identity` narrows the digest to the listed fields while `toWire` keeps every field | same file › `identity narrows the digest to the listed fields` | DONE |
| 5 | Acceptance 1: same identity + different excluded values ⇒ identical digest; every field round-trips through `toWire`/`fromWire` | `zorphy/test/generation/polymorphic_intent_digest_test.dart` › `identity fields hash, excluded fields still round-trip` | DONE |
| 6 | Acceptance 2: an `identity` symbol naming no field is `ZORPHY_E009` | same file › `an invalid identity symbol is a ZORPHY_E009 diagnostic` | DONE |
| 7 | An ignored identity field is `ZORPHY_E009` | same file › `an ignored identity field is a ZORPHY_E009 diagnostic` | DONE |
| 8 | A redacted field in the digest is `ZORPHY_E010`; excluded is accepted | same file › `a redacted field in the digest …` / `a redacted field excluded …` | DONE |
