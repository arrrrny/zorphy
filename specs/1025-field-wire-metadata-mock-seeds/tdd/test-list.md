# TDD Test List — 1025: `@ZorphyField` wire metadata & enum-collection mock seeds

Feature: `@ZorphyField(wireName:, ignore:)` is the first-party field wire
metadata (with `@JsonKey(name:, ignore:)` recognized as the fallback until the
3.9.0 drop), threaded through parser, resolver, emitters and the runtime
descriptor; enum collections seed their mock values. RED evidence for the
cycles lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `ZorphyField` annotation form carries `wireName` / `ignore`; the runtime descriptor forwards them | `zorphy_annotation/test/zorphy_field_test.dart` | COMPLETE |
| 2 | The parser prefers `@ZorphyField(wireName:)` and falls back to `@JsonKey(name:)` | `zorphy/test/parser/issue_1025_field_wire_metadata_test.dart` | COMPLETE |
| 3 | The resolver honors both annotations for wire name / ignore and rejects duplicate wire keys | `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` | COMPLETE |
| 4 | The boundary/patch/intent/pointer/fields emitters carry the declared wire name and ignore | `zorphy/test/emission/issue_1025_field_wire_metadata_test.dart` | COMPLETE |
| 5 | The runtime descriptor and mock seeding for list/enum-map field kinds | `zorphy/test/runtime/issue_1025_field_wire_metadata_runtime_test.dart` | COMPLETE |
| 6 | The committed public-API golden reflects the `ZorphyField` annotation members | `zorphy/test/api/api_summary_golden_test.dart` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of the touched emitters.** The emission layer is
  mutation adapter-excluded by declaration; the merge gate owns the rest.
