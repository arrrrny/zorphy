# TDD Cycle Log — #1456: AST `add-field`, v3 scaffolding, mutation commands, data-driven umbrella

Scope (this PR, issue #1456):

- `zorphy/lib/src/cli/entity_creator/field_helpers.dart` — AST `_insertFields`
  (criterion 1), `_removeMemberText`/`_rewriteImports` (criterion 3),
  `_findEntityClass` bare-fallback removal + empty-fields validation order
  (regressions).
- `zorphy/lib/src/cli/services/import_resolver.dart` — data-driven umbrella
  resolution, `UmbrellaConfig` hook (criterion 4).
- `zorphy/lib/src/cli/entity_creator.dart` +
  `entity_creator/creation_helpers.dart` — umbrella config threading,
  `removeField`/`addVariant`/`addIndex` (criterion 3), pubspec
  `zorphy.umbrella` read (criterion 4 hook).
- `zorphy/lib/src/cli/generators/entity_template_generator.dart` — v3 flag
  emission (criterion 2).
- Tests: `test/cli/entity_creator_test.dart`,
  `test/cli/services/import_resolver_test.dart`,
  `test/cli/commands/entity_commands_test.dart`,
  `test/cli/entity_creator/field_helpers_test.dart`,
  `test/cli/generators/entity_template_generator_test.dart`,
  `test/runtime/entity_creator_test.dart`.

The umbrella type set is no longer hardcoded: it is discovered by scanning the
installed umbrella package (`.dart_tool/package_config.json` → package root →
`lib/**/*.dart` via the analyzer), cached per root, with an optional
`UmbrellaConfig` override (explicit types / custom packageName / barrel /
packageConfigPath) and a pubspec `zorphy.umbrella` opt-in. A `$` type with no
sibling and no umbrella is a local forward reference (review #1422 safe
direction); the old 41-name list is gone.

## Cycle 1 — RED→GREEN: criterion 4, a type beyond the old 41 is umbrella-provided (data-driven scan)

**RED evidence** (forcing the former hardcoded 41-set — no scan — which lacks
`ZfaBrandNewArchetype`):

```
$ dart test -j 2 test/cli/services/import_resolver_test.dart --plain-name "NOT in any old hardcoded list"
00:00 +0 -1: resolveImports — umbrella-provided $-#1421 discovers an umbrella type that is NOT in any old hardcoded list (criterion 4 data-driven scan) [E]
  Expected: not contains 'import \'../zfa_brand_new_archetype/zfa_brand_new_archetype.dart\';'
    Actual: Set:['import \'../zfa_brand_new_archetype/zfa_brand_new_archetype.dart\';']
→ 00:00 +0 -1: Some tests failed.
```

The old hardcoded list did not contain the archetype, so the resolver treated
it as a local forward reference and emitted the broken relative import
(#1421 bug, extended). 

**GREEN:** with the package-config scan, the same test passes — the resolver
discovers `ZfaBrandNewArchetype` by scanning the installed zuraffa_core fixture:

```
$ dart test -j 2 test/cli/services/import_resolver_test.dart --plain-name "NOT in any old hardcoded list"
00:00 +1: All tests passed!
```

Also green: explicit `UmbrellaConfig.types` override (works without a scan),
custom `packageName` (`my_core`) honoured, and umbrella-not-installed with no
explicit types → forward reference (no hardcoded fallback). Full
`test/cli/services/import_resolver_test.dart` → `All tests passed!` (11 tests).

## Cycle 2 — RED→GREEN: regression, a bare class must not match a `$` entity (`_findEntityClass`)

The AST rewrite added a bare-class fallback that let `addFields('other')`
silently edit a non-archetype `class Other {}`.

**RED evidence:**

```
$ dart test -j 2 test/runtime/entity_creator_test.dart --plain-name "unmatched class yields a typed failure"
00:00 +0 -1: EntityCreator.addFields an unmatched class yields a typed failure [E]
  Expected: false
    Actual: <true>
→ 00:00 +0 -1: Some tests failed.
```

**GREEN:** `_findEntityClass` now targets only the `$ClassName` archetype (a
bare class is not the entity → clean failure). Full
`test/runtime/entity_creator_test.dart` → `All tests passed!` (71 tests).

## Cycle 3 — RED→GREEN: regression, empty fields must still validate the class exists (`_insertFields`)

The AST rewrite short-circuited on `fields.isEmpty` before the class check,
so a missing class with no fields wrongly succeeded.

**RED evidence:**

```
$ dart test -j 2 test/cli/typed_exception_handling_test.dart --plain-name "addFields returns a structured failure with stack trace"
00:00 +0 -1: EntityCreator typed exception handling addFields returns a structured failure with stack trace on error [E]
  Expected: false
    Actual: <true>
→ 00:00 +0 -1: Some tests failed.
```

**GREEN:** the empty-fields short-circuit now runs AFTER the class-existence
check (and the stale "falls back to bare" comment was corrected). Full
`test/cli/typed_exception_handling_test.dart` → `All tests passed!` (13 tests).

## Cycle 4 — GREEN: criterion 1/2/3 behaviors (no red needed — implemented first with the fixtures above in the loop)

- AST `add-field` (criterion 1): `_insertFields` parses with `parseString`,
  targets the exact `$ClassName`, rejects duplicates, computes missing imports
  via `ImportResolver`, inserts at AST offsets, formats with `DartFormatter`.
  `test/cli/entity_creator_test.dart` + `test/cli/entity_creator/field_helpers_test.dart` green.
- v3 scaffolding (criterion 2): `FieldDefinition`/`EntityConfig`/`IndexDefinition`
  v3 flags + `@ZorphyIndex.path` + entity knobs; default scaffolds stay
  byte-identical. `test/cli/generators/entity_template_generator_test.dart` +
  `test/cli/models/entity_config_test.dart` green.
- Mutation commands (criterion 3): `remove-field`/`add-variant`/`add-index`
  (`EntityCreator.removeField/addVariant/addIndex` + CLI commands wired in
  `runner.dart`), with import pruning by URI (quote-style aware) and the
  range-removal (not insert) fix. `test/cli/entity_creator_test.dart` +
  `test/cli/commands/entity_commands_test.dart` green (146 cli-slice tests).
- Nested-brace insertion (criterion 1, runtime): the new field appends after
  the last member (before the class closing brace), not inside a nested brace
  and not before the existing member. The runtime `afNest` assertion was
  updated from the old prepend expectation to the corrected append (aligned
  with the cli append test and the test name "inserts after it"); the static
  field is asserted intact. Full `test/runtime/entity_creator_test.dart` → `All tests passed!` (71 tests).

## Gate results

- `dart format` on all changed files: clean.
- `dart analyze` on all changed lib/test files: `No issues found!`.
- `bash scripts/check_test_pairing.sh`: `OK — 6 source(s) checked, baseline is clean and shrank-only.`
- Changed-slice tests: `test/cli` (6 files, 146 tests) and
  `test/runtime/entity_creator_test.dart` (71 tests) all pass.