# TDD Test List — 969: generated toString() prints sensitive fields verbatim

Feature: a field-level `@ZorphyRedacted()` marker (on an abstract getter or a
real field) is carried through the parser IR and the composer into the
emitter, whose generated `toString()` prints `<redacted>` instead of the
field's value. Every other generated surface (wire codec, equality,
`copyWith`, patch) is unchanged.

The RED evidence for the behavior rows lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A getter annotated `@ZorphyRedacted()` is masked in the generated `toString()` | `zorphy/test/emission/polymorphic_class_emitter_test.dart` (`a redacted getter is masked in toString`) | DONE |
| 2 | A real field annotated `@ZorphyRedacted()` is masked in the generated `toString()` | `zorphy/test/emission/polymorphic_class_emitter_test.dart` (`a redacted real field is masked in toString`) | DONE |
| 3 | An unannotated field still interpolates its value | `zorphy/test/emission/polymorphic_class_emitter_test.dart` (`an unredacted field still prints its value`) | DONE |
| 4 | The annotation checker matches the real annotation element on a getter and on a field, and rejects an unannotated declaration | `zorphy/test/parser/archetype_parser_test.dart` | DONE |
| 5 | `ZorphyFieldIr.isRedacted` is read from the getter and from the declaring field, and defaults to false | `zorphy/test/parser/polymorphic_ir_test.dart` (`the flag is read from a getter and from a real field, off by default`) | DONE |
| 6 | The resolved field carries the flag through `HierarchyResolver.resolveLibrary` | `zorphy/test/parser/hierarchy_resolver_test.dart` (`a declared field carries the flag from its getter or its declaring field`) | DONE |
| 7 | The composer forwards the flag so an inherited redacted field is masked in the child's `toString()`, while an ordinary inherited field keeps its interpolation | `zorphy/test/emission/archetype_composer_test.dart` | DONE |
| 8 | `@ZorphyRedacted` is a const, parameterless marker exported from the annotation barrel and applicable to a getter, a field and a parameter | `zorphy_annotation/test/archetypes_test.dart` | DONE |

## Not in this PR (named, not silently dropped)

- **Inheritance of the annotation across a re-declaration.** When a subtype
  re-declares an inherited member, the nearest declaration wins (the same
  rule `@ZorphyDomainBool` follows): the subtype must repeat
  `@ZorphyRedacted()` to keep the mask. Dart annotations are not inherited on
  members, and making redaction sticky across names would be a union-semantics
  change the issue did not ask for. A field only inherited (not re-declared)
  keeps its mask, which row 7 pins.
- **Redaction on the wire.** The issue asks for `toString()` only; the wire
  form, equality, `copyWith` and the patch envelope still carry the value.
