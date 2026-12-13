# TDD Test List — 1025: field wire metadata and enum-collection mock seeds

Feature: `@ZorphyField(wireName:, ignore:)` and URI-recognized
`@JsonKey(name:)` metadata on a declared field, honoured by the parser, the
emitter and the runtime wire shape; plus the `WireKind.listEnum` /
`WireKind.stringKeyEnumMap` mock seeds, so a generated mock for a
`List<Enum>` / `Map<String, Enum>` field seeds real variants instead of empty
values (arrrrny/zorphy#1025, shipped on the 3.8.2 line as #1061).

The generic `fromWire<T>` / `descriptor<T>` half is tracked separately (it
collides with the shipped ZRP-009 generic codec contract, #272) and is not part
of this spec's acceptance set.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The `ZorphyField(wireName:, ignore:)` annotation form exists, and `asObject` forwards both fields | `zorphy_annotation/test/zorphy_field_test.dart` | DONE |
| 2 | A field annotated with `wireName:` is parsed and emitted under that wire name, and an `ignore:` field is left out of the wire map | `zorphy/test/parser/issue_1025_field_wire_metadata_test.dart`, `zorphy/test/emission/issue_1025_field_wire_metadata_test.dart` | DONE |
| 3 | The generated `toWire` / `fromWire` pair round-trips the annotated field names at runtime | `zorphy/test/runtime/issue_1025_field_wire_metadata_runtime_test.dart` | DONE |
| 4 | `WireKind.listEnum` and `WireKind.stringKeyEnumMap` seed real enum variants in a generated mock instead of empty collections | `zorphy/test/runtime/wire_kind_evaluated_test.dart` | DONE |
| 5 | The wire-capability matrix pins which shapes carry `toWire`, so a metadata-only field cannot silently acquire one | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |

## Notes

- Rows 2 and 5 are the regression guards for the two mistakes this spec's review
  caught: a metadata field emitting an unannotated wire key, and a shape gaining
  a codec it never declared.
- `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` covers the
  resolver path the metadata rides through; it is mutation-scope coverage rather
  than an acceptance behavior of its own.
