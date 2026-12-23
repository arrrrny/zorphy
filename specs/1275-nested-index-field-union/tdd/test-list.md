# TDD Test List — 1275: nested index paths, field wire options, generic `$`-lowering

Backfilled from `tdd/cycle-log.md` (the spec shipped without this list, which the
release gate `test/release/tdd_backfill_completeness_test.dart` requires). Every
row below is a behavior the cycle log records RED-then-GREEN; the failing
command and output live in `tdd/cycle-log.md`.

- Source: `zorphy_annotation/lib/src/zorphy_field.dart` (`nestedPaths`, wire options)
- Source: `zorphy/lib/src/parser/hierarchy_resolver/` (nested path segments)
- Source: `zorphy/lib/src/emission/entity_descriptor_generator/` (index emission)

## Cycles → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A nested index path emits an RFC 6901 pointer, a getter chain and a guarded write bridge | `zorphy/test/emission/zorphy_index_emission_test.dart` | DONE |
| 2 | `@ZorphyField(includeIfNull: false)` omits null keys on `toWire()`; `unknownEnumValue` maps the unknown variant | `zorphy/test/emission/issue_1275_index_field_union_test.dart` | DONE |
| 3 | Default values lower their generic type arguments | `zorphy/test/emission/issue_1275_index_field_union_test.dart` | DONE |
| 4 | `ZorphyIndex.paths` renamed to `nestedPaths` so a downstream extension is not shadowed (base red, #1281) | `zorphy/test/api/api_summary_golden_test.dart`, `zorphy_annotation/test/zorphy_field_test.dart` | DONE |
| 5 | Union generic lowering keeps the variant factories | `zorphy/test/emission/polymorphic_class_emitter/variant_factories_test.dart`, `zorphy/test/emission/union_root_factories_and_statics_test.dart` | DONE |
