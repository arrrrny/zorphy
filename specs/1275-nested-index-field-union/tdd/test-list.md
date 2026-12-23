# TDD Test List — 1275: nested index paths, field wire options, generic arg lowering

Feature: `@ZorphyIndex.path(['current.observedAtMillis'])` validates nested
`@ZorphyValue` getter chains and emits `ZorphyField` descriptors with RFC 6901
pointers; `@ZorphyField(includeIfNull:, unknownEnumValue:)` is honored by
`BoundaryCodecEmitter`; `@ZorphyUnion` redirecting factories lower `$`-prefixed
type names inside generic arguments. Companion to
`specs/1275-nested-index-field-union/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | `@ZorphyField(includeIfNull:, unknownEnumValue:)` and `@ZorphyIndex.path`/`paths` exist on the annotations | `zorphy_annotation/test/zorphy_field_test.dart` | DONE |
| 2 | A nested path component emits a `ZorphyField` for the full RFC 6901 pointer | `zorphy/test/emission/zorphy_index_emission_test.dart` | DONE |
| 3 | A nested path naming a non-visible getter reports `ZORPHY_E007` before emission | `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` (`an unknown leaf getter reports E007`, `a non-@ZorphyValue intermediate type reports E007`) | DONE |
| 4 | `includeIfNull` omits a null field and `unknownEnumValue` decodes an unknown enum name in tolerant mode | `zorphy/test/emission/issue_1275_index_field_union_test.dart` | DONE |
| 5 | A redirecting union factory lowers `$`-prefixed names inside generic arguments | `zorphy/test/emission/issue_1275_index_field_union_test.dart` | DONE |

## Notes

- Row 2's pointer is asserted on the emitted descriptor, not only on the
  resolver verdict, because the index emitter is where the nested path becomes
  a field.
- Row 5 covers the generic-argument spelling: the analyzer displays the
  lowered name, so only an emitted-and-compiled part proves the `$` inside
  `<…>` was rewritten.
