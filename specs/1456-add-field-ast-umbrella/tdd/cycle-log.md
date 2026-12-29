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
  `test/runtime/entity_creator_test.dart` (71 tests) all pass.## Cycle 5 — review fixes of #1497 (this fixes task, round 2)

Fixing the review comments on the reviewed head `edfa2436` (17 inline
findings + the walkthrough). Each row: RED = the pre-fix behavior the review
documented, GREEN = the regression test added/updated and now green.
`dart analyze` on all changed lib/test files: `No issues found!`;
`test/cli` + `test/runtime/entity_creator_test.dart` green (251 tests).

- #1/#17 `entity_config.dart` `FieldDefinition.parse` — RED: the full
  `split(':')` cut `mockExample` URLs/maps into extra parts (rejected) and
  silently accepted `json=a,b` as the wire name; the error said
  "comma-separated". GREEN: split only the name/type separators (colons in
  meta preserved); a bare comma outside quotes/braces is rejected with a
  semicolon-separated message. Tests: `rejects a bare comma inside a meta
  token`, `preserves colons inside a mockExample URL / map literal` (+ the
  existing `Map<String, int>`/generic test still green).
- #2/#3 comments — RED: stale bare-class-fallback doc and a garbled
  leftover-draft comment. GREEN: comments corrected (doc-only, no behavior).
- #4 `entity_creator.dart` `addVariant` — RED: a factory name collision
  (`factory $Result.none() = $NoContent`, no `$None` class) was not rejected.
  GREEN: reject an existing constructor named `variant.factoryName`.
  Test: `add-variant rejects an existing factory name even without a class`.
- #5 `addVariant` — RED: variant fields were not normalized and their imports
  were not added (sibling/umbrella imports missing). GREEN: variant fields go
  through `FieldNormalizer` + `ImportResolver`, new imports added while
  preserving the union's existing imports. (Covered by the add-variant suite.)
- #6 `addVariant` — RED: on an empty union body the factory was spliced at
  `body.offset` (before the `{`) → invalid/formatting failure. GREEN: insert
  after the opening brace. Test: `add-variant inserts the factory into an
  empty union body`.
- #7 `addIndex` — RED: the duplicate guard was a substring compare
  (`#sku` matched `#skuCode`, `unique:true` matched `unique: true`).
  GREEN: parse the existing annotation's components/unique structurally and
  compare ordered values + uniqueness. (Covered by the add-index suite; the
  `#id`-duplicate test still passes.)
- #8 `EntityCreator` — RED: implicit umbrella/config were read from
  `baseOutputDir`, not the effective output dir. GREEN: `_effectiveUmbrellaFor`
  / `_effectivePackageConfigPathFor` / `_pubspecUmbrellaFor` resolve from the
  effective output package, explicit overrides preserved; applied in
  create/addFields/removeField-path/addVariant/generateSubtypeFiles. Test:
  `add-fields resolves the umbrella from the effective output dir`.
- #9 `field_helpers.dart` `_findEntityClass` — RED: the second-order `$$Foo`
  archetype was not matched (bare `Foo` was, per the stale comment). GREEN:
  match `$Foo` then `$$Foo`, never a bare class. Test:
  `add-fields targets the second-order $$Foo archetype, not a bare class`.
- #10 `field_helpers.dart` `_importInsertionOffset` — RED: a file with only a
  `library` directive got the new import at offset 0 (before the library →
  LIBRARY_DIRECTIVE_NOT_FIRST). GREEN: return the library directive's end
  before falling back to 0.
- #11 `removeField` — RED: removing one variable of
  `final String a = 'a', b = 'b';` deleted both (or reported the other
  missing). GREEN: remove precisely the requested variable (either position),
  never an unrequested one. Test:
  `remove-field removes one variable of a multi-variable declaration`.
- #12/#13/#14 `_rewriteImports` (removal) — RED: recomputing imports from
  getters reconstructed without external markers invented an enum barrel for
  a retained `Uri` (#12); pruning used only the target class's getters and
  dropped the umbrella a retained `@ZorphyEntity` needed (#13); replacing the
  contiguous import block deleted exports/comments between imports (#14).
  GREEN: prune-only, whole-file, per-range, conservative — a sibling is
  pruned only when its type is referenced nowhere; the umbrella and enums
  barrel are retained; exports/comments survive. Tests:
  `adds no enum barrel for a retained external Uri`,
  `keeps the enums barrel a real enum still needs`,
  `keeps the zuraffa_core umbrella when @ZorphyEntity remains`,
  `keeps a sibling import another class still uses`,
  `preserves exports and comments between imports`.
- #15 `entity_template_generator.dart` — RED: path indexes emitted the
  unnamed `@ZorphyIndex([...])` (leaves nestedPaths null → ZORPHY_E007) in
  both the scaffold and `generateIndexAnnotation`. GREEN: emit
  `@ZorphyIndex.path([...])` for path indexes, unnamed for symbol indexes;
  updated the 3 expectations (`entity_creator_test.dart:303`,
  `entity_commands_test.dart:742`, `entity_template_generator_test.dart:941`).
- #16 `generateUnionFactory` — RED: emitted `required name: Type` (invalid)
  and `({ })` for an empty merged set. GREEN: `required Type name` and `()`
  when empty; updated `entity_creator_test.dart:237-238`.
- #18 `runner_test.dart` — RED: the paired test did not assert the three
  mutation registrations. GREEN: assert `remove-field`/`add-variant`/
  `add-index` are registered with the injected sinks.
- #19/#20 `import_resolver.dart` — RED: an absolute `file:///` rootUri was
  not resolved to a path (umbrella not discovered), and `parseString` threw
  on a syntactically invalid umbrella file instead of skipping it. GREEN:
  resolve `rootUri` as a URI against the config file URI then `toFilePath()`,
  and pass `throwIfDiagnostics: false`. Tests:
  `an absolute file:// rootUri resolves to the umbrella root (#19)`,
  `a syntactically invalid umbrella file is skipped, not fatal (#20)`.
- Walkthrough "generics" inconclusive — the head has no generics surface
  (claimed in the PR, not implemented). Resolution: follow-up issue filed and
  referenced in the PR summary; not a code fix in this round.

Gate results (this round):
- `dart analyze` on all changed lib/test files: `No issues found!`.
- Changed-slice tests: the 7 CLI test files + `test/runtime/entity_creator_test.dart` → `All tests passed!` (251).
- `bash scripts/check_test_pairing.sh` and
  `bash scripts/tdd_artifact_gate.sh --base origin/master --head HEAD`:
  recorded after commit/push.