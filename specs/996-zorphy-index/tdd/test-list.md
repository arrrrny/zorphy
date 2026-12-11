# TDD Test List — 996: `@ZorphyIndex`

Feature: declared indexes on an entity, exposed through the generated
descriptor. RED evidence for the cycles below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `@ZorphyIndex` is repeatable and normalizes `#field` / `[#a, #b]`; `unique` defaults false; a non-symbol shape is rejected | `zorphy_annotation/test/zorphy_index_test.dart` | COMPLETE |
| 2 | `ZorphyIndex<T>` carries the name, ordered `ZorphyField<T, Object?>` list and uniqueness | same file | COMPLETE |
| 3 | The parser reads repeated annotations in declaration order, with `unique` and `name` | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` (`reads repeated @ZorphyIndex…`) | COMPLETE |
| 4 | `@ZorphyIndex([#sellerId, #channel])` emits `ListingIndexes.sellerIdChannel`; `unique` and declared names are honoured; `descriptor.indexes` returns `all` in order | `zorphy/test/emission/zorphy_index_emission_test.dart` | COMPLETE |
| 5 | An entity with no index answers an empty const list and emits no registry class | same file | COMPLETE |
| 6 | `zorphy create --index` emits repeatable annotations in order, auto-declaring missing components; `IndexDefinition.parse` handles `:unique` and rejects empty/duplicate components | `zorphy/test/cli/entity_creator_emission_test.dart` | COMPLETE |
| 7 | `zorphy validate` errors on an index over an undeclared field and warns with `@ZorphyIndex` fix hint on an uncovered equality query; a covering index silences it; a sibling impl field counts | `zorphy/test/validate_test.dart` (`indexes (issue #996)`) | COMPLETE |
| 8 | A unique index seeds its components linearly in the seed | `zorphy/test/golden/mock_data_golden_test.dart` | COMPLETE |
| 9 | The committed public-API golden reflects `EntityConfig.indexes` / `IndexDefinition` / `ZorphyEntityDescriptor.indexes` | `zorphy/test/api/api_summary_golden_test.dart` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **The joint planner test with `arrrrny/zuraffa_core#236`.** A downstream repo,
  not runnable from this checkout; the descriptor surface it consumes is
  delivered here.
- **A full mutation sweep of the touched files.** The emitter is adapter-excluded
  by declaration; the remaining files are covered by their slice tests, and the
  merge gate owns the full sweep.
