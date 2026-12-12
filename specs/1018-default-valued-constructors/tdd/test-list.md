# TDD Test List — 1018: default-valued constructors on the generated archetypes

Feature: a `@Zorphy*` spec that declares defaults on its constructor parameters
(`const $ClientConfig({this.timeout = const Duration(seconds: 30), ...})`)
generates constructors that carry those defaults, so a config archetype
instantiates with no boilerplate:

- the #823 const mirror already carries them for a bare `const` constructor;
- `fromTrusted` now carries them too (a defaulted field is optional there, a
  field with neither a default nor nullability stays `required`);
- `fromWire` applies them for an absent key, while a key present with the wrong
  shape still records its `FieldViolation`;
- a default the generated class cannot resolve (the spec's own static, a member
  of another archetype) is not carried, exactly as the #823 mirror refuses it.

Companion to `specs/1018-default-valued-constructors/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior (issue #1018 criterion) | Test | Status |
|---|----------------------------------|------|--------|
| 1 | `fromTrusted` carries scalar and collection defaults; only a field with neither a default nor nullability is `required` | `zorphy/test/emission/issue_1018_default_constructors_test.dart` — `scalar and collection defaults land on the trusted seam` | DONE |
| 2 | A defaulted collection is still snapshotted by `fromTrusted` | same file — `a defaulted collection is still snapshotted` | DONE |
| 3 | The #823 const mirror and the trusted seam coexist | same file — `the spec const mirror and the trusted seam coexist` | DONE |
| 4 | `fromWire` decodes an omitted key to the declared default, per field | same file — `an omitted key decodes to the declared default` | DONE |
| 5 | A key present with the wrong shape is still a violation (the default is a fallback for absence, not a swallower) | same file — `a present but corrupt key is still a violation` | DONE |
| 6 | A default naming the spec's own static is refused; the field stays required | same file — `a default naming the spec own static keeps the field required` | DONE |
| 7 | A default constructing another archetype is refused; the field stays required | same file — `a default constructing another archetype keeps the field required` | DONE |
| 8 | A `$Child` in a default's TYPE position lowers to the generated `Child` | same file — `a model type in a default lowers to the generated type` | DONE |
| 9 | The generated constructors compile and run under `dart analyze --fatal-infos`: `ClientConfig()`, `ClientConfig.fromTrusted()` and `ClientConfig.fromWire({})` | same file — `default constructors compile and run under --fatal-infos` | DONE |
| 10 | The wire-capability matrix proves an omitted-key default for every Enforced boundary kind that can carry one, and names why the rest cannot | `zorphy/test/release/wire_capability_matrix_test.dart` — group `constructor defaults honor the matrix (#1018)` | DONE |
| 11 | The #607 pin that forbade defaults on `fromTrusted` is superseded and now asserts the #1018 contract | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` — `fromTrusted carries the declared defaults (#1018 supersedes #607)` | DONE |
| 12 | The #823 pin on `fromTrusted`'s required collection parameter is updated: the default rides there too, the snapshot stays | `zorphy/test/emission/issue_823_const_constructor_test.dart` — `fromTrusted keeps its defensive snapshot alongside the const ctor` | DONE |

## Notes

- The const-constructor half of the issue's acceptance criteria is #823's,
  already shipped in #826; these tests keep its output pinned rather than
  re-deciding it.
- The archetype-reference regex moved from `HierarchyResolver` to
  `parser/bare_identifier.dart` so the parser and both emitters refuse the same
  defaults with one definition; `test/parser/bare_identifier_test.dart` owns
  the shared pattern's assertions.
