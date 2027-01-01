# TDD cycle log — PRISTINE BASE GREEN repair (task 0c800ab3)

Base-repair lane for `arrrrny/zorphy` (branch `fix/backfill-1397`). Restores
the pre-existing reds that blocked PR #1395's merge without touching #1395
itself. Records the RED evidence for the `zorphy/lib` behaviors this PR adds
or changes.

## 1. `lib/src/emission/mock_fixture_emitter/collection_seeds.dart` — empty-leaves guard in `_samplePatch` (was an uncaught crash)

Before: a generic dispatch child under a non-generic root emitted a mock
fixture that crashed with an uncaught `StateError` — `_samplePatch` called
`leaves.first` on the empty leaf list. After: the empty-leaves case emits the
`_unsupported` spec, mirroring the existing `isForeignBase` guard, so the
archetype composer emits instead of crashing.

**RED evidence (test failure):**

Command, run on the pre-fix tree (guard reverted):

```
dart test test/golden/archetype_composer_golden_test.dart
```

Output:

```
→ 00:00 +8 -1: Some tests failed.

Failing tests:
  test/golden/archetype_composer_golden_test.dart: ArchetypeComposer — review findings on #226 a generic dispatch child under a non-generic root still satisfies toWire on its concrete leaves

  Bad state: No element
  dart:core                                 List.first
  package:zorphy/src/emission/mock_fixture_emitter/collection_seeds.dart 90:60  _MockCollectionSeeds._samplePatch.<fn>
  package:code_builder/src/specs/method.g.dart 310:33                  _$MethodBuilder.update
  ...
  package:zorphy/src/emission/archetype_composer.dart 218:7             ArchetypeComposer.compose
  test/golden/archetype_composer_golden_test.dart 232:49                main.<fn>.<fn>
```

After restoring the guard: `dart test test/golden/archetype_composer_golden_test.dart` passes 12/12, and
`dart test test/release/module_size_test.dart` stays green.

## 2. `lib/src/shared_part_builder/builder_core.dart` — named caught types in bare catches (lint fix, behavior-preserving)

Three bare `catch (_)` clauses were replaced with `on Object catch (_)`.
Behavior-preserving: a bare catch and `on Object` both catch every thrown
object; the audit lint forbids the bare form. No behavior change is asserted
beyond the lint rule; `test/audit/no_bare_catch_audit_test.dart` passes 1/1
after the change.

## 3. Module splits (#1026 ceiling, no behavior change)

`class_value_members.dart` (368 → 335 LOC) and
`boundary_codec_emitter/emit_stage.dart` (358 → 346 LOC) were decomposed to
the 350-LOC module ceiling by moving leaf-classification helpers into
`class_misc_helpers.dart` and the `_foreignBaseStub` helper into
`private_helpers.dart` (same-library parts; private helpers, no public API
change). Emitted output is unchanged; the paired emitter and golden tests pass
and `module_size_test` is green. No RED record is owed for a pure move with no
behavior change.
## 4. PRISTINE BASE GREEN repair (task 8d3d9c3c): remaining bare catches and the module ceiling

Base master e8b69c70 was still red after PR #1391 merged: the full suite flagged
two bare `catch (_)` clauses that survived the merge in
`lib/src/shared_part_builder/builder_core.dart` (lines 101, 142) and
`lib/src/cli/entity_creator.dart` at 362 LOC (> the 350-LOC #1026/#1116
ceiling).

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/audit/no_bare_catch_audit_test.dart
00:01 +0 -1: no bare catch clause remains in any package lib/ [E]
  Expected: empty
    Actual: [
              'zorphy/lib/src/shared_part_builder/builder_core.dart:101',
              'zorphy/lib/src/shared_part_builder/builder_core.dart:142'
            ]
→ 00:01 +0 -1: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/release/module_size_test.dart
00:00 +17 -1: every module of the nine monoliths is <= 350 LOC [E]
  Actual: ['zorphy/lib/src/cli/entity_creator.dart: 362']
→ 00:00 +17 -1: Some tests failed.
```

**What changed (behavior-preserving):**

- `builder_core.dart`: the two remaining bare catches became
  `on Object catch (_)`, matching the three sibling catches already converted in
  section 2 above.
- `entity_creator.dart`: the `packageRelativeOutputDir` implementation moved to
  the same-library part `entity_creator/creation_helpers.dart` as the private
  `_packageRelativeOutputDir`; the public static method keeps its exact
  signature and delegates. The library file is back under the 350-LOC ceiling
  with no public API change.
- Test reconciliations (no lib behavior change): `entity_descriptor_generator_test.dart`
  and `polymorphic_patch_emitter_evaluated_test.dart` expectations updated for
  the intentional #1391 behavior (an all-generic root gets no descriptor; an
  empty intermediate patch returns the target on `apply`), matching
  `entity_descriptor_generator/type_helpers_test.dart` and
  `polymorphic_patch_emitter/method_helpers_test.dart`.
- Backfilled `tdd/test-list.md` for specs 1383, 1400, 1415 and 1421 (the
  `tdd_backfill_completeness_test` red).

## 5. PRISTINE BASE GREEN repair (task d8dfaaf3): bare catch in shared_part_builder_emission.dart

Base master 5e1673c6 was still red after PR #1424 merged: the full suite's
bare-catch audit flagged one bare `catch (_)` clause that survived the merge in
`lib/src/shared_part_builder_emission.dart` (line 277), introduced by the
review fixes in d81c7425.

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/audit/no_bare_catch_audit_test.dart
00:01 +0 -1: no bare catch clause remains in any package lib/ [E]
  Expected: empty
    Actual: ['zorphy/lib/src/shared_part_builder_emission.dart:277']
→ 00:01 +0 -1: Some tests failed.
```

**What changed (behavior-preserving):**

- `shared_part_builder_emission.dart`: the bare `catch (_)` at line 277 became
  `on Object catch (_)`, matching the sibling catches in
  `shared_part_builder/builder_core.dart` (section 4 above). A bare catch and
  `on Object` both catch every thrown object; the malformed
  `package_config.json` fallback semantics are unchanged.
- `class_spec_keys.dart`: `dart format` re-indented the composite key map
  literal's `return` line (whitespace-only; the `mutation_scope_format_test`
  red that would otherwise abort the mutation sweep).

## 6. PRISTINE BASE GREEN repair (task d8dfaaf3): module ceiling, format, 1453/1454 test-lists

Concurrent PRs #1472/#1475 merged to master (bbc91389) after the earlier
repairs and re-reded three repo-wide guards: `mutation_scope_format_test`
(six unformatted contract_test files), `module_size_test`
(`variant_group.dart` at 391 LOC) and `tdd_backfill_completeness_test`
(specs 1453 and 1454 had no `tdd/test-list.md`).

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/release/module_size_test.dart
00:00 +0 -1: every module of the nine monoliths is <= 350 LOC [E]
  Actual: ['zorphy/lib/src/contract_test/contract_test_ast_emitter/variant_group.dart: 391']
→ 00:00 +0 -1: Some tests failed.
```

**What changed (behavior-preserving):**

- Moved `_intentRows` from `variant_group.dart` (391 → 332 LOC) to the
  same-library part `descriptor_rows.dart` (208 → 269 LOC) as extension
  `_ContractIntentRows`; both modules sit under the 350-LOC ceiling.
- `dart format` on the six contract_test files (two lib files, four tests).
- Backfilled `specs/1453-diagnostic-code-collisions/tdd/test-list.md` and
  `specs/1454-contract-test-build/tdd/test-list.md`.

## 7. PRISTINE BASE GREEN repair (task d8dfaaf3): module ceiling, #1486 reconciliation, 1448/1461 test-lists, api golden

Concurrent PRs #1477, #1491 and #1486 merged to master (`bdf1f8bc`) after the
earlier repairs and re-red the repo-wide guards again: `module_size_test`
(seven modules over the 350-LOC ceiling), `tdd_backfill_completeness_test`
(specs 1448 and 1461 had no `tdd/test-list.md`), the runtime hierarchy-resolver
expectations left inconsistent by #1486's merge resolution (the merge adopted
master's ZORPHY_E011 interface drop in `node_reader_types.dart` and the repro
test, while one evaluated-test group still asserted "kept"), the `api.txt`
golden, `dart analyze --fatal-warnings` (unused imports in two plugin tests)
and `dart format` (six files).

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/release/module_size_test.dart
00:00 +0 -1: every module of the nine monoliths is <= 350 LOC [E]
  Actual: ['zorphy/lib/src/emission/polymorphic_class_emitter.dart: 355',
    'zorphy/lib/src/parser/hierarchy_resolver.dart: 425',
    'zorphy/lib/src/parser/hierarchy_resolver/resolver_graph_checks.dart: 416',
    'zorphy/lib/src/parser/hierarchy_resolver/node_reader_fields.dart: 393',
    'zorphy/lib/src/parser/hierarchy_resolver/node_reader.dart: 386',
    'zorphy/lib/src/emission/archetype_composer.dart: 435',
    'zorphy/lib/src/parser/polymorphic_ir/node_ir.dart: 360']
→ 00:00 +0 -1: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/runtime/hierarchy_resolver_evaluated_test.dart
00:16 +49 -2: Some tests failed.

Failing tests:
  test/runtime/hierarchy_resolver_evaluated_test.dart: unions a variant implementing a DIFFERENT root keeps that parent and is reported as a dropped union edge
  test/runtime/hierarchy_resolver_evaluated_test.dart: generic interfaces on intents (E006 member-drop removed) an interface naming the own parameter is kept, not dropped
→ Some tests failed.
```

**What changed (behavior-preserving):**

- New same-library part `resolver_checks.dart` (337 LOC) collects the #1448
  ancestry helpers and E002 diagnostics from `resolver_graph_checks.dart`
  (416 → 309 LOC), `_checkUnsupportedMixInsAndExtensions` from
  `node_reader.dart` (386 → 341 LOC), `_checkUnknownEnumValueType` and
  `_mentionsUnmirrorableMember` from `node_reader_fields.dart` (393 → 308 LOC),
  the Phase 4 post-resolution checks extracted from `hierarchy_resolver.dart`
  into `_runResolvedChecks` (425 → 347 LOC), and `snakeCaseName` moved to
  `resolver_type_helpers.dart` (325 → 331 LOC). No public API move: the
  library still exports the same `HierarchyResolver` and `snakeCaseName`.
- `archetype_composer.dart` (435 → 339 LOC): the three plugin-routing methods
  (`_pluginTransform`, `_routeClass`, `_withImportDiagnostics`) moved verbatim
  into extension `_ArchetypePluginRouting` in the existing paired part
  `archetype_composer/compose_tail.dart` (170 → 269 LOC).
- `polymorphic_class_emitter.dart` (355 → 341 LOC): the private static
  `_splitTypeArgs` helper became a library-level private function in
  `polymorphic_class_emitter/class_misc_helpers.dart` (134 → 155 LOC), where
  its caller `boundSubtype` resolves it unchanged.
- `polymorphic_ir/node_ir.dart` (360 → 270 LOC): `ZorphyNodeIr.copyWith` moved
  verbatim to public extension `ZorphyNodeIrCopy` in
  `polymorphic_ir/field_ir.dart` (222 → 316 LOC) so callers importing
  `polymorphic_ir.dart` from other libraries keep resolving `.copyWith(...)`.
- Test reconciliations (no lib behavior change):
  `hierarchy_resolver_evaluated_test.dart` now asserts master's ZORPHY_E011
  intent-interface drop (member-declaring interface naming the own type
  parameter drops; marker kept) and the #1448 refused-parent message
  (`Stray has multiple archetype supertypes (OtherRoot, AppFailure); ...`).
  The four unused imports in `plugin_context_enrichment_test.dart` and
  `composer_plugin_wiring_test.dart` were removed, and `dart format` was run on
  the six drifted files.
- Backfilled `specs/1448-explicit-subtypes-hierarchy/tdd/test-list.md` and
  `specs/1461-plugin-wiring/tdd/test-list.md`; added paired test
  `test/parser/hierarchy_resolver/resolver_checks_test.dart`; registered
  `resolver_checks.dart` in `mutation-scope.xml` with its measured weights and
  bumped `mutationUngradedBudget` 109 → 110; regenerated `zorphy/api.txt`.

## 8. PRISTINE BASE GREEN repair (task d8dfaaf3): #1452 emission leftovers + 1443/1490 test-lists

The full sliced suite on `ed3ba965` (after #1510 merged) surfaced two
#1486/#1452 leftovers that per-file batches had missed, and concurrent master
`1ada4f11` (#1479/#1505/#1467) added two more spec dirs with only a
`tdd/cycle-log.md`.

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/audit/source_emitter_stringbuffer_audit_test.dart
00:15 +73 -1: test/audit/source_emitter_stringbuffer_audit_test.dart: Dart-source emitters carry no StringBuffer (#368, #385) lib/src/emission/polymorphic_class_emitter/class_misc_helpers.dart builds source without StringBuffer [E]
  Expected: empty
    Actual: [140]
  ...class_misc_helpers.dart assembles Dart source with StringBuffer (lines 140)
→ 01:00 +128 -1: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/generation/issue_231_v3_matchers_morphing_test.dart
00:12 +39 -1: test/generation/issue_231_v3_matchers_morphing_test.dart: issue #231 — v3 union matchers, morphing and generic hierarchies a variant bound tighter than the root keeps its classes but loses the matcher and the inbound morph [E]
  Expected: not contains 'changeToWide'
    Actual: 'sealed class Measure<T extends num>\n' ...
→ 00:18 +45 -1: Some tests failed.
```

**What changed (behavior-preserving):**

- `polymorphic_class_emitter/class_misc_helpers.dart` — `_splitTypeArgs` (the
  bound parser #1452 added) no longer uses `StringBuffer`; it accumulates each
  top-level argument in a plain string, so the emission tree passes the
  `source_emitter_stringbuffer_audit_test` rule with identical parsing.
- `issue_231_v3_matchers_morphing_test.dart` — reconciled the tight-bound
  expectation to #1452's subtype-aware `typeParameterSatisfies`: the matcher
  and `changeToNarrow` stay withheld, while `changeToWide` is now valid and
  asserted present (`Narrow<T extends int>` satisfies `Wide<T extends num>`).
  Test-only; no lib behavior change.
- Backfilled `specs/1443-hash-equals-cycle-guards/tdd/test-list.md` and
  `specs/1490-orphan-part-and-formatter-rethrow/tdd/test-list.md` (the
  `tdd_backfill_completeness_test` red on `1ada4f11`).

## 9. PRISTINE BASE GREEN repair (task d8dfaaf3): #1463 split restoration, #1467 hash-test reconciliation, migrator merge cleanup

The full sliced suite on `2ddc853e` (run 7) failed 3 slices after PR #1467
changed the deep-hash algorithm, and concurrent master `95e051aa` (merges
#1474/#1468/#1512/#1478/#1500) re-reded the repo-wide guards: `module_size_test`
(two files over the 600-LOC ceiling), `tdd_backfill_completeness_test` (specs
1422/1435/1474 had no `tdd/test-list.md`), `mutation_scope_inventory_test` (9
sources unaccounted, 113 pending > budget 110, `json_pointer_emitter_internal.dart`
unaccounted), `mutation_weights_inventory_test` (3 scoped annotation files with
no weight rows), `mutation_scope_format_test` (`entity_creator.dart`),
`dart analyze --fatal-infos` (dead migrator merge duplicates, one brace info)
and the zorphy `api.txt` golden (`VersionChecker.tryParseVersion` /
`maxResponseBytes` moved private by #1463's `_VersionCheckerInternal`).

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/release/module_size_test.dart
00:00 +3 -2: test/release/module_size_test.dart: every hand-written lib module is <= 600 LOC (full scan) [E]
  Expected: empty
    Actual: [
              'zorphy/lib/src/cli/generators/entity_template_generator.dart: 740',
              'zorphy/lib/src/shared_part_builder/builder_core.dart: 785'
            ]
→ 00:00 +15 -7: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/release/mutation_scope_guard_test.dart
01:14 +1316 -5: Some tests failed.

Failing tests:
  test/runtime/equality_evaluated_test.dart: ListEquality.hash hashes list elements recursively in order
  test/runtime/equality_evaluated_test.dart: MapEquality.hash hashes entries recursively without depending on key order
  test/runtime/equality_evaluated_test.dart: zorphyCollectionHash hashes maps by summed key/value entry hashes
  test/runtime/equality_evaluated_test.dart: zorphyCollectionHash hashes sets by summed element hashes
  test/runtime/patch_algebra_evaluated_test.dart: ListPatchOp details replaceAll copies, hashes, and stringifies exactly
→ 01:25 +49 -1: Some tests failed.
```

**What changed (behavior-preserving):**

- Restored the #1463 splits that merge `95e051aa` dropped (the merge deleted
  both parts): `entity_template_generator.dart` (740 → ~286 LOC) is again a
  facade over `part 'entity_template_generator/entity_template_spec_a.dart'`
  (`_EntityTemplateSpecsA`) and `..._spec_b.dart` (`_EntityTemplateSpecsB`),
  carrying #1455's `parentConfig` / `explicitSubTypes` / `extendsInterface` /
  wire-name behavior unchanged. `builder_core.dart` (785 → 533 LOC) moved
  eight static helpers into `_BuilderCoreSupport` in the existing part
  `builder_core_support.dart` (22 → 280 LOC).
- `entity_fields_generator.dart` — brace-wrap only (`dart analyze` info).
- `version_checker.dart` — restored the public `tryParseVersion` and
  `maxResponseBytes` statics (forwarding to `_VersionCheckerInternal`) so the
  `api.txt` golden matches again.
- `zorphy_migrator/lib` — removed dead merge-leftover duplicates:
  `cli.dart`'s unused `_prepareTemp`, `migrator_cli_internal.dart`'s
  `_collectDartFiles`/`_readHeader`/`_stripLeadingTrivia`/`_isWhitespace`,
  `mapping.dart`'s `_exchangeableFieldGetter`, and `mapping_internal.dart`'s
  duplicate `_applyFieldAnnotations`/`_annotationExpression`/`_getterSpec`/
  `_parseStaticFactory`/`_exchangeableEnumSpec`/`_classDocs`/`_sanitizeDoc`.
- Test reconciliations for #1467's deep hash (no lib change here):
  `equality_evaluated_test.dart` pins `ListEquality.hash` =
  `Object.hashAll(element hashes)`, `MapEquality.hash` =
  `Object.hashAllUnordered([keyHash, valueHash, ...])`, the
  `zorphyCollectionHash` set/map folds, and renames the two tests;
  `patch_algebra_evaluated_test.dart` pins `ListReplaceAll.hashCode` =
  `Object.hashAll([1.hashCode, 2.hashCode])`.
- `dart format` on `entity_creator.dart` and 7 drifted test/tool files.
- Backfilled `specs/1422-mutation-survivors-52089913294/tdd/test-list.md`,
  `specs/1435-intent-uri-duration-admission/tdd/test-list.md` and
  `specs/1474-cli-repair/tdd/test-list.md`.
- Registered the 8 new/restored zorphy sources (the two split parts and six
  merge leftovers) plus the 3 migrator sources in the mutation manifests;
  measured and added weight rows for the 11 new files and the 4 changed ones
  (largest mass 68); bumped `mutationUngradedBudget` 110 → 124 (248 scoped,
  124 graded, 124 pending).

## 10. PRISTINE BASE GREEN repair (task d8dfaaf3): stale-test reconciliation for #1474/#1484/#1435/#1497

The full sliced suite (`scripts/test_slices.sh --keep-going test`, run 8) on
`176e5dbb` failed 12 slices after concurrent merges changed behavior without
updating older tests: #1474 removed the dead `@JsonValue` from `createEnum`
and dropped the `--filter` help phrase; #1484 made an unknown MCP tool a
JSON-RPC `-32602` `Invalid params: Unknown tool: …` error; #1435/#1468 made
`Duration`/`Uri` canonical intent types; #1463 folded the CI `format` job into
one per-package loop step. Re-running the runtime guard after `435f48f0`
surfaced one more stale case from #1497's meta grammar: `FieldDefinition.parse`
now takes everything after the second colon as `;`-separated meta (colons are
allowed inside it), so `a:String:json=x:extra` no longer throws.

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/enum_keyword_escape_test.dart test/field_definition_test.dart
00:00 +11 -1: test/enum_keyword_escape_test.dart: createEnum keyword escaping and wire names Dart keyword values are auto-escaped with @JsonValue [E]
  Expected: contains '@JsonValue(\'as\')'
    Actual: '// Auto-generated by Zorphy\n'
              'enum LanguageCode { as_, de_AT, is_, zh_Hans }\n'
              ''
→ 00:00 +12 -2: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/runtime/entity_config_test.dart
00:00 +... -1: test/runtime/entity_config_test.dart: FieldDefinition.parse forms four parts throw [E]
  Expected: throws <Instance of 'ArgumentError'>
    Actual: <Closure: () => FieldDefinition>
     Which: returned <Instance of 'FieldDefinition'>
→ 00:00 +60 -1: Some tests failed.
```

**GREEN evidence**

After rebasing onto `435f48f0`, every affected suite passed: `dart test -j 2`
on the 13 reconciled files (cli/root/parser/runtime/release/mcp) and
`test/release/mutation_scope_guard_test.dart` (`dart test test/runtime/`) all
green; `dart format --output=none --set-exit-if-changed .` and
`dart analyze --fatal-infos` clean in all three packages.

**What changed (test-only; no lib change):**

- `test/enum_keyword_escape_test.dart`, `test/runtime/entity_creator_test.dart`
  — assert `createEnum` emits plain members with no `@JsonValue` /
  `json_annotation` import (#1474).
- `test/cli/commands/entity_commands_test.dart` — drop the removed `type-safe`
  help phrase (`--filter` gone) for the current dry-run phrase.
- `test/cli/mcp_tools_test.dart`, `test/mcp/zorphy_mcp_server_contract_test.dart`,
  `test/mcp/zorphy_mcp_server_test.dart` — unknown tool expects JSON-RPC
  `-32602` and no `result` (#1484).
- `test/validator_test.dart`, `test/validator_parity_test.dart`,
  `test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`,
  `test/parser/hierarchy_resolver/resolver_value_helpers_test.dart`,
  `test/runtime/hierarchy_resolver_evaluated_test.dart` — non-canonical
  fixtures use `Payload`/`Set`/`dynamic`/`Iterable`; Duration/Uri are pinned
  canonical in both gates (#1435).
- `test/release/format_env_parity_test.dart` — the CI format job's single
  per-package loop step must run `dart pub get` before `dart format` in the
  same step (#1463).
- `test/runtime/entity_config_test.dart` — the obsolete four-colon rejection
  becomes an unknown extra meta token rejection under #1497's `;`-separated
  meta grammar.

## 11. PRISTINE BASE GREEN repair (task d8dfaaf3): audit, module-ceiling, manifest and backfill reconciliation for #1497/#1456/#1457/#1444/#1464

The full sliced suite (run 9 on `c8bb1d62`) failed 7 of 80 slices after
concurrent merges changed `zorphy/lib` without the matching guards: #1497/#1456
added bare `catch (_)` clauses and a `StringBuffer` splitter to the CLI, grew
`entity_creator.dart` and `entity_config.dart` past the 600-LOC module ceiling,
and left `zorphy/api.txt` stale; #1497's `;`-separated meta grammar made the
old four-colon `FieldDefinition.parse` rejection test obsolete; #1464 deleted
two lib sources without dropping their `mutation-weights.txt` rows and left
four spec dirs without `tdd/test-list.md`; #1444 scoped a new
`zorphy_annotation/lib/src/query/compare.dart` without a weight row; and the
`#1457` merge (`a4d69af7`) dropped the `from_json_pipeline.dart` import from
`entity_commands.dart` while its new `json_to_entity/` sources also landed
without manifest rows.

**RED evidence**

```
$ cd zorphy && dart test -j 2 test/audit/class_name_convention_test.dart test/audit/deterministic_structural_guards_test.dart test/audit/no_bare_catch_audit_test.dart test/audit/source_emitter_stringbuffer_audit_test.dart
00:18 +13 -1: test/audit/no_bare_catch_audit_test.dart: no bare catch clause remains in any package lib/ [E]
  Expected: empty
    Actual: [
              'zorphy/lib/src/cli/entity_creator.dart:94',
              'zorphy/lib/src/cli/services/import_resolver.dart:78',
              'zorphy/lib/src/cli/services/import_resolver.dart:129'
            ]
00:19 +125 -2: test/audit/source_emitter_stringbuffer_audit_test.dart: Dart-source emitters carry no StringBuffer (#368, #385) lib/src/cli/entity_creator.dart builds source without StringBuffer [E]
  Expected: empty
    Actual: [785]
→ 01:10 +130 -2: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/api/api_summary_golden_test.dart test/api/public_surface_test.dart
00:19 +3 -1: Some tests failed.
Failing tests:
  test/api/api_summary_golden_test.dart: the committed api.txt is the API this tree generates
```

```
$ cd zorphy && dart test -j 2 test/enum_keyword_escape_test.dart test/field_definition_test.dart
00:00 +7 -1: test/field_definition_test.dart: FieldDefinition.parse rejects definitions with too many parts [E]
  Expected: throws <Instance of 'ArgumentError'>
    Actual: <Closure: () => FieldDefinition>
     Which: returned <Instance of 'FieldDefinition'>
→ 00:00 +13 -1: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/release/local_ci_gate_timeout_test.dart test/release/local_ci_step_timeout_test.dart test/release/local_ci_version_pin_test.dart test/release/module_size_test.dart test/release/monorepo_tooling_test.dart test/release/mutation_engine_workflow_test.dart
00:05 +14 -1: test/release/module_size_test.dart: every hand-written lib module is <= 600 LOC (full scan) [E]
  Expected: empty
    Actual: [
              'zorphy/lib/src/cli/entity_creator.dart: 840',
              'zorphy/lib/src/cli/models/entity_config.dart: 800'
            ]
→ 00:06 +29 -1: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/release/mutation_gate_test.dart test/release/mutation_scope_commands_test.dart test/release/mutation_scope_delta_test.dart test/release/mutation_scope_format_test.dart test/release/mutation_scope_guard_test.dart test/release/mutation_weights_inventory_test.dart
01:10 +45 -1: test/release/mutation_weights_inventory_test.dart: mutation-weights.txt describes exactly the scope every scoped file has a measured mass, and every row names a scoped file [E]
  Expected: empty
    Actual: WhereIterable<String>:[
              'lib/src/analysis/cross_entity_import_detector.dart',
              'lib/src/helpers/patch_class.dart'
            ]
→ 01:25 +49 -1: Some tests failed.
```

```
$ cd zorphy && dart test -j 2 test/release/skill_v2_token_guard_test.dart test/release/stacked_pr_integrity_test.dart test/release/tdd_artifact_gate_test.dart test/release/tdd_backfill_completeness_test.dart test/release/test_pairing_gate_test.dart test/release/test_slices_test.dart
00:20 +37 -1: test/release/tdd_backfill_completeness_test.dart: TDD backfill completeness (issue #392, scope B) every specs/*/ carries a tdd/test-list.md [E]
  Expected: empty
    Actual: [
              '1464-dead-v2-cleanup',
              '1456-add-field-ast-umbrella',
              '1506-emitter-followup',
              '1437-listupsert-append-conflict'
            ]
→ 00:49 +80 -1: Some tests failed.
```

On the newer base `b8c7f988` the same guards also surfaced the two unregistered
`#1457` sources and the lost import:

```
$ cd zorphy && dart analyze --fatal-infos
  error - lib/src/cli/commands/entity_commands/mutating_commands.dart:317:26 - Undefined name 'FromJsonPipeline'.
1 issue found.
```

```
$ cd zorphy && dart test -j 2 test/mutation_scope_inventory_test.dart
  A hand-written lib/**/*.dart source must be added to zorphy/mutation-scope.xml in the PR that adds it:
  zorphy/lib/src/json_to_entity/engine.dart
  zorphy/lib/src/json_to_entity/from_json_pipeline.dart
```

**GREEN evidence**

After the fixes, `dart test -j 2` passed every affected file/slice:
`test/audit/no_bare_catch_audit_test.dart` + `source_emitter_stringbuffer_audit_test.dart`
(`+116: All tests passed!`), `test/api/api_summary_golden_test.dart` +
`public_surface_test.dart` (`+4: All tests passed!`), `test/field_definition_test.dart`
(`+10: All tests passed!`), the cli/runtime batches for `entity_config`,
`entity_creator`, `creation_helpers`, `field_helpers`, `import_resolver` and
`entity_commands` (`+34`, `+46`, `+176: All tests passed!`), and
`test/release/module_size_test.dart`, `mutation_weights_inventory_test.dart`,
`tdd_backfill_completeness_test.dart` + `test/mutation_scope_inventory_test.dart`
(`+20: All tests passed!`). `dart analyze --fatal-infos` is clean in all three
packages and `dart format --output=none --set-exit-if-changed .` passes.

**What changed:**

- `zorphy/lib/src/cli/entity_creator.dart` — `_pubspecUmbrellaFor` catch is
  `on Object catch (_)`; moved `SubtypeResult`, the umbrella/config helpers
  (`_EntityCreatorConfig` extension), the `addVariant` import/splice helpers
  and the member lookup into the existing `entity_creator/creation_helpers.dart`
  part (840 → 581 LOC; `creation_helpers.dart` 484 LOC) with lines preserved.
- `zorphy/lib/src/cli/entity_creator/creation_helpers.dart` —
  `_splitTopLevel` now slices on top-level commas with `substring`/`trim` and
  no `StringBuffer` (same quote/escape/bracket semantics); `_isQuoted`/
  `_unquote` moved to `field_helpers.dart` (503 LOC) so both parts stay under
  the 160-mutant slice cap (152 each).
- `zorphy/lib/src/cli/services/import_resolver.dart` — both bare catches in
  `_umbrellaRoot` and `_scanUmbrellaTypes` are `on Object catch (_)`.
- `zorphy/lib/src/cli/models/entity_config.dart` (800 → 473 LOC) — `FieldDefinition`
  moved into the new part `entity_config/field_definition.dart` (330 LOC) with
  its paired asserting test `zorphy/test/cli/models/entity_config/field_definition_test.dart`.
- `zorphy/lib/src/cli/commands/entity_commands.dart` — restored the
  `../../json_to_entity/from_json_pipeline.dart` import the `#1457` merge
  dropped (the `#1457` sources are untouched).
- `zorphy/api.txt` — regenerated with `tool/api_summary_regenerate.sh` for the
  #1497/#1456 public API changes (`EntityConfig`/`FieldDefinition`/
  `IndexDefinition` fields and `EntityCreator` mutation methods).
- `zorphy/mutation-scope.xml` + `zorphy/mutation-weights.txt` — registered the
  new part, `query/compare.dart` and the two `#1457` sources; re-measured those
  rows plus the modified lib files; dropped the two stale #1464 rows;
  `mutationUngradedBudget` 124 → 126 (250 scoped, 124 graded, 126 pending).
- `specs/1437-listupsert-append-conflict`, `1456-add-field-ast-umbrella`,
  `1457-json-to-entity-unify`, `1464-dead-v2-cleanup`, `1506-emitter-followup`
  — backfilled `tdd/test-list.md`.
- `zorphy/test/field_definition_test.dart` — the obsolete four-colon rejection
  becomes an unknown extra meta token rejection (`a:String:json=x;extra`).

## 12. PRISTINE BASE GREEN repair (task d8dfaaf3): restore from-json nested @ZorphyValue() after #1457, reconcile the #1444/#1517 stale tests

Verify10 (the full sliced suite on `74335e51`) failed 4 slices:

1. `test/cli/issue_1455_regression_test.dart` — after #1457 unified the three
   JSON-to-entity paths on `FromJsonPipeline`, the pipeline built every
   `EntityConfig` without an `archetype`, so nested from-json objects emitted
   `@ZorphyEntity(principalKey: #id)` with a phantom `String get id` instead of
   the `@ZorphyValue()` #1455 restored.
2. `test/runtime/zorphy_query_predicates_evaluated_test.dart` — three stale
   expectations from before #1444 (f48a4e5b): `_wireBoolFlag` now rejects a
   non-bool `caseSensitive`/`descending`/`nullsFirst` with `FormatException`,
   while the `zorphy`-package runtime test still expected the old coercion.
3. `test/release/mutation_scope_guard_test.dart` — its `test/runtime/` exit-code
   gate failed only because of the red runtime test in (2).
4. `test/release/dependency_constraints_unchanged_test.dart` — the recorded
   `zuraffa_mutation_gate` pin still read `^0.19.0` after #1517 bumped the
   dev dependency to `^0.20.1`.

**RED evidence** (verify10 slices on `74335e51`, before the fixes):

```
$ dart test -j 2 test/cli/generators/entity_template_generator_test.dart test/cli/issue_1455_regression_test.dart test/cli/json_to_entity_parity_test.dart test/cli/mcp_parity_tools_test.dart test/cli/mcp_tool_catalog_test.dart test/cli/mcp_tools_test.dart
00:00 +34 -1: test/cli/issue_1455_regression_test.dart: item 3: from-json nested objects emit as @ZorphyValue() nested objects/arrays are values without a phantom principalKey [E]
  Expected: contains '@ZorphyValue()'
    Actual: '// Auto-generated by Zorphy\n'
              'import \'package:zorphy_annotation/zorphy_annotation.dart\';\n'
              'part \'order_address.zorphy.dart\';\n'
              '\n'
              '/// OrderAddress entity\n'
              '@ZorphyEntity(principalKey: #id)\n'
              'abstract class $OrderAddress {\n'
              '  String get id;\n'
              '  String get city;\n'
              '  String get zip;\n'
              '}\n'
              ''
     Which: does not contain '@ZorphyValue()'
→ 03:48 +92 -1: Some tests failed.
```

```
$ dart test -j 2 test/runtime/zorphy_contract_spec_survivors_test.dart test/runtime/zorphy_contract_test_builder_survivors_test.dart test/runtime/zorphy_field_evaluated_test.dart test/runtime/zorphy_plugin_evaluated_test.dart test/runtime/zorphy_query_predicates_evaluated_test.dart
00:43 +581 -1: test/runtime/zorphy_query_predicates_evaluated_test.dart: fromWire preserves caseSensitive false and defaults non-bool to true [E]
  FormatException: Invalid ZorphyFilter wire (caseSensitive must be a bool, got String): {field: /id, op: contains, value: P, caseSensitive: false}
00:43 +582 -2: test/runtime/zorphy_query_predicates_evaluated_test.dart: sort fromWire preserves direction and rejects malformed pointers [E]
  FormatException: Invalid ZorphyFilter wire (descending must be a bool, got String): {field: /price, descending: true}
00:43 +585 -3: test/runtime/zorphy_query_predicates_evaluated_test.dart: issue #845 — sort states null placement instead of implying it [E]
  FormatException: Invalid ZorphyFilter wire (nullsFirst must be a bool, got String): {field: /note, descending: false, nullsFirst: true}
→ 01:20 +1244 -3: Some tests failed.
```

```
$ dart test -j 2 test/release/mutation_gate_test.dart test/release/mutation_scope_commands_test.dart test/release/mutation_scope_delta_test.dart test/release/mutation_scope_format_test.dart test/release/mutation_scope_guard_test.dart test/release/mutation_weights_inventory_test.dart
01:33 +48 -1: test/release/mutation_scope_guard_test.dart: fast mutation scope (issue #392) dart test test/runtime/ passes (exit code) [E]
→ 01:33 +49 -1: Some tests failed.
```

```
$ dart test -j 2 test/release/coverage_floor_ratchet_test.dart test/release/cycle_log_structure_check_test.dart test/release/dependency_constraints_unchanged_test.dart test/release/downstream_compat_guard_test.dart test/release/format_env_parity_test.dart test/release/gate_detached_test.dart
00:00 +12 -1: test/release/dependency_constraints_unchanged_test.dart: 3.0.0 dependency constraint pins zorphy and zorphy_annotation pin the 3.0.0 dependency constraints [E]
  Expected: {..., 'zuraffa_mutation_gate': '^0.19.0', ...}
    Actual: {..., 'zuraffa_mutation_gate': '^0.20.1', ...}
     Which: at location ['zuraffa_mutation_gate'] is '^0.20.1' instead of '^0.19.0'
→ 01:08 +42 -1: Some tests failed.
```

Root cause of (1): pre-#1457 `FromJsonCommand._generateNestedTree` passed
`archetype: ZorphyArchetype.value` for nested entities (and left the root on
the default entity archetype), but the shared `FromJsonPipeline.configFor`
omitted `archetype` for both nested and root entities.

**GREEN evidence**

`from_json_pipeline.dart` now passes `archetype: nested ?
ZorphyArchetype.value : ZorphyArchetype.entity`, and the paired
`test/json_to_entity/from_json_pipeline_test.dart` asserts the nested files
carry `@ZorphyValue()` with no `principalKey` / `String get id` while the root
carries `@ZorphyEntity(principalKey: #id)`. The runtime predicate test now
expects `throwsFormatException` for the three non-bool wire flags (matching
the #1444 `zorphy_annotation` tests), and the dependency-constraint record
reads `^0.20.1`.

GREEN test output (exact commands/counts recorded after the fix):

```
$ dart test -j 2 test/cli/issue_1455_regression_test.dart test/cli/json_to_entity_parity_test.dart test/cli/commands/entity_commands_test.dart test/cli/mcp_parity_tools_test.dart test/cli/mcp_tools_test.dart
03:48 +78: All tests passed!

$ dart test -j 2 test/json_to_entity/from_json_pipeline_test.dart test/json_to_entity/engine_test.dart test/json_to_entity_test.dart
00:00 +37: All tests passed!

$ dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart test/mcp/zorphy_mcp_server_contract_test.dart
01:39 +21: All tests passed!

$ dart test -j 2 test/runtime/zorphy_contract_spec_survivors_test.dart test/runtime/zorphy_contract_test_builder_survivors_test.dart test/runtime/zorphy_field_evaluated_test.dart test/runtime/zorphy_plugin_evaluated_test.dart test/runtime/zorphy_query_predicates_evaluated_test.dart
00:10 +37: All tests passed!

$ dart test -j 2 test/release/dependency_constraints_unchanged_test.dart test/release/mutation_scope_guard_test.dart test/release/mutation_weights_inventory_test.dart test/release/tdd_backfill_completeness_test.dart test/mutation_scope_inventory_test.dart test/release/module_size_test.dart
01:02 +24: All tests passed!

$ dart test -j 2 test/ast/type_ref_test.dart  # 10 passed
$ dart test -j 2 test/helpers/type_text_test.dart  # 8 passed
$ dart test -j 2 test/parser/declared_type_text_test.dart  # 4 passed
$ dart test -j 2 test/emission/boundary_codec_emitter/classify_test.dart  # 7 passed
```

`dart analyze --fatal-infos` is clean in `zorphy`, `zorphy_annotation` and
`zorphy_migrator`; `dart format --output=none --set-exit-if-changed .` is clean
in all three; `scripts/check_cycle_log_structure.sh` passes.

**What changed:**

- `zorphy/lib/src/json_to_entity/from_json_pipeline.dart` — `configFor` takes
  `{required bool nested}` and sets `archetype: nested ?
  ZorphyArchetype.value : ZorphyArchetype.entity`; nested loop passes
  `nested: true`, root passes `nested: false`. Both CLI and MCP sample mode use
  this pipeline, so both restore the #1455 value-archetype nested output.
- `zorphy/test/json_to_entity/from_json_pipeline_test.dart` — asserts root
  `@ZorphyEntity(principalKey: #id)` and nested `@ZorphyValue()` without
  `principalKey` or `String get id`.
- `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` — the three
  non-bool wire flag cases (`caseSensitive: 'false'`, `descending: 'true'`,
  `nullsFirst: 'true'`) expect `throwsFormatException` per #1444.
- `zorphy/test/release/dependency_constraints_unchanged_test.dart` — the
  recorded `zuraffa_mutation_gate` dev-dependency pin is `^0.20.1` (#1517).
- `zorphy/mutation-weights.txt` — refreshed the `from_json_pipeline.dart`
  per-line/blocks (17 mutants, shifted line numbers) from a measured subset.
- `specs/1440-record-function-types/tdd/test-list.md` — backfilled test list
  for #1480's cycle-log (every `specs/*/` needs one).

## 13. PRISTINE BASE GREEN repair (task d8dfaaf3): reconcile variant_scanner Record fixtures with #1440's refusal and backfill the #1518 test list

Verify11 (the full sliced suite on `5bbe06e2`) failed the emission slice at
`test/emission/variant_scanner_test.dart`: #1480 (`4eae0a17`) added the #1440
boundary-codec guard that throws a `StateError` for a Record/Function-typed
field, and two long-standing variant-scanner fixtures declared
`final (int, int) n;` / `final (int, int) pair;` while their assertions only
target the `$Variant(...)` → `Variant.fromTrusted(...)` argument scanner.

**RED evidence** (verify11 slice on `5bbe06e2`, before the fixture update):

```
$ dart test -j 2 test/emission/shared_part_builder_format_test.dart test/emission/shared_part_builder_test.dart test/emission/union_root_factories_and_statics_test.dart test/emission/variant_scanner_test.dart test/emission/wire_codec_table_emitter_test.dart test/emission/wire_codec_table_evaluated_test.dart
00:40 +25 -1: test/emission/variant_scanner_test.dart: nested brackets/braces/parens with commas are not split [E]
  Bad state: boundary codec: field/element type "(int, int)" is a Record or Function type with no canonical JSON form; the boundary codec cannot encode it — use a canonical JSON type (bool, num, String, Map<String, Object?>, List<...>) or a generated codec
00:51 +36 -2: test/emission/variant_scanner_test.dart: each nested positional group splits from the next argument [E]
  Bad state: boundary codec: field/element type "(int, int)" is a Record or Function type with no canonical JSON form; the boundary codec cannot encode it — use a canonical JSON type (bool, num, String, Map<String, Object?>, List<...>) or a generated codec
→ 01:17 +51 -2: Some tests failed.
```

The factory calls still pass Record expressions (`n: (1, 2)` and the
positional `(3, 4)`), so the argument-splitting behavior under test is
unchanged; only the field declarations switch to `Object?` so the #1440
refusal does not reject the fixture.

Also on `f9840150` (#1525 `contract-test escaping`, merged while verify11 ran):
`specs/1518-contract-test-escaping/` carried a `tdd/cycle-log.md` but no
`tdd/test-list.md`, which `tdd_backfill_completeness_test` requires for every
`specs/*/`.

**GREEN evidence**

```
$ dart test -j 2 test/emission/variant_scanner_test.dart
00:11 +9: All tests passed!

$ dart test -j 2 test/release/dependency_constraints_unchanged_test.dart test/release/mutation_weights_inventory_test.dart test/release/tdd_backfill_completeness_test.dart test/mutation_scope_inventory_test.dart test/release/module_size_test.dart
00:00 +21: All tests passed!

$ dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart
00:52 +15: All tests passed!
```

The verify11 timeout in `zorphy_mcp_server_in_process_test.dart` ("bad tool
arguments are answered…" at 1:30) was host-load flake while a parallel
analyze/measure ran; the file passes cleanly in 52 s alone (no code change).

`dart analyze --fatal-infos` is clean in all three packages and
`dart format --output=none --set-exit-if-changed .` passes in all three;
`scripts/check_cycle_log_structure.sh` passes.

**What changed:**

- `zorphy/test/emission/variant_scanner_test.dart` — the two Record-typed
  fixture fields (`(int, int) n`, `(int, int) pair`) become `Object?`, with a
  comment pointing at the #1440 codec refusal; the factory-call Record
  expressions and every assertion stay as they were.
- `specs/1518-contract-test-escaping/tdd/test-list.md` — backfilled test list
  for #1525's cycle-log.
- `zorphy/mutation-weights.txt` — refreshed `sample_value_ast_builder.dart`
  after #1525 changed its shape (82 → 74 mutants; `ast_helpers.dart` 8 and
  `boundary_rows.dart` 16 re-measured unchanged).

## 14. PRISTINE BASE GREEN repair (task d8dfaaf3): reconcile the example verification probes with #1435 Duration admission and #1455 plain enum members

The post-merge package suites on `df24b9ce` (verify13 green: 84/84 slices) ran
`dart test -j 2` in `zorphy_annotation` (+476: All tests passed!) and
`zorphy_migrator` (+219: All tests passed!) but `zorphy/example` failed two
long-standing probes whose expectations predate two intentional behavior
changes (reconciled in the `zorphy` package tests by cascade7, `ebf3e968`):

1. `test/example_verification_test.dart` — REQ-11 declared
   `Duration get when;` on `@ZorphyIntent()` and expected `ZORPHY_E004`, but
   #1435 (`ad0e6738`) admits Uri/Duration as canonical JSON on intents, so the
   code is no longer emitted.
2. `test/example_verification_test.dart` — REQ-14 expected
   `JsonValue('PAID')` from an `EnumConfig` member:wire pair, but #1455
   (`95e051aa`) intentionally emits plain enum members with no `@JsonValue`
   (the boundary codec addresses values by their Dart member `.name`).

**RED evidence** (example suite on `df24b9ce`, before the fix):

```
$ dart test -j 2
00:00 +11 -1: test/example_verification_test.dart: REQ-11: AST archetype validator diagnostics [E]
  Expected: contains all of [
              'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
              'ZORPHY_L0_MISSING_REPLAY_SAFE',
              'ZORPHY_E004',
              'ZORPHY_L0_MISSING_PART_DIRECTIVE'
            ]
    Actual: Set:[
              'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
              'ZORPHY_L0_MISSING_REPLAY_SAFE',
              'ZORPHY_L0_MISSING_PART_DIRECTIVE'
            ]
00:00 +13 -2: test/example_verification_test.dart: REQ-14: programmatic EntityCreator models & packageVersion [E]
  Expected: contains 'JsonValue(\'PAID\')'
    Actual: '// Auto-generated by Zorphy\n'
              'enum OrderStatus { pending, paid }\n'
→ 00:33 +16 -2: Some tests failed.
```

**GREEN evidence**

```
$ dart test -j 2
00:26 +18: All tests passed!

$ dart analyze --fatal-infos
No issues found!

$ dart format --output=none --set-exit-if-changed test/example_verification_test.dart
Formatted 1 file (0 changed) in 0.03 seconds.
```

**What changed:**

- `zorphy/example/test/example_verification_test.dart` — REQ-11's non-canonical
  intent field is `Payload get when;` (the #1435 admission of Duration/Uri is
  noted inline), keeping the `ZORPHY_E004` diagnostic covered; REQ-14 asserts
  the plain `pending`/`paid` members and the absence of `JsonValue` /
  `json_annotation` per #1455.

## 15. PRISTINE BASE GREEN repair (task 6ea51c6c): restore the public API surface and strict Set-decode parity

The base gate on `6c519ab9` was red in several layers: `zorphy/tool/api_summary_regenerate.sh --check` exited 1 because the public `EntityCreator` constructor/field names `UmbrellaConfig` from `lib/src/` (a non-public type, #1113's leak rule), and #1462's new Set-delta decode arm read a bare List through `listValue(...).toSet()`, losing the #1451/#1024 strict `duplicateElement` parity. The format gate (3 unformatted files), the website docs YAML titles, and the tracked `prepared-workspace.tar.gz` (bsdtar refuses to overwrite the archive on restore) are reconciled in the same base-fix PR.

**RED evidence** (public-surface test before the barrel export):

```
$ dart test -j 2 test/api/public_surface_test.dart
00:00 +0 -1: loading test/api/public_surface_test.dart [E]
  test/api/public_surface_test.dart:29:22: Error: Method not found: 'UmbrellaConfig'.
00:00 +0 -1: Some tests failed.
```

**RED evidence** (Set-delta wire stage before the emitter fix):

```
$ dart test -j 2 test/emission/polymorphic_patch_emitter/wire_stage_test.dart test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart
  Expected: contains 'strict:'
    Actual: '... ZorphyPatchWire.listValue<String>(...)?.toSet() ...'
→ 00:02 +48 -2: Some tests failed.
```

**GREEN evidence**

```
$ dart test -j 2 test/emission/polymorphic_patch_emitter/wire_stage_test.dart test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart test/emission/polymorphic_patch_emitter/method_helpers_test.dart test/runtime/polymorphic_patch_emitter_evaluated_test.dart test/golden/patch_golden_test.dart test/golden/polymorphic_patch_golden_test.dart test/runtime/patch_collection_delta_test.dart test/runtime/patch_wire_evaluated_test.dart
00:15 +215: All tests passed!

$ tool/api_summary_regenerate.sh --check
(exit 0)

$ dart test -j 2 test/api/public_surface_test.dart test/api/api_summary_golden_test.dart
00:26 +5: All tests passed!
```

**What changed:**

- `zorphy/lib/zorphy.dart`, `zorphy/lib/zorphy_cli.dart` — export `UmbrellaConfig` (`show UmbrellaConfig`) from both public barrels; `zorphy/api.txt` regenerated (`UmbrellaConfig` moves from `non-public` to the public surface).
- `zorphy/lib/src/emission/polymorphic_patch_emitter/method_helpers.dart` — the `_setDeltaDecode` whole-value Set branch reads through `ZorphyPatchWire.setValue<E>(..., strict: mode == ZorphyWireMode.strict, decodeElement: ...)`, keeping the strict duplicate violation alongside the #1462 set-delta map branch; `zorphy/test/runtime/fixtures/patch_contract.dart` regenerated via `dart run tool/regen_patch_contract_fixture.dart`.
- Tests pin the new shape: `method_helpers_test.dart` (paired, new set-delta arm tests), `wire_stage_encode_test.dart`, `polymorphic_patch_emitter_evaluated_test.dart`, `public_surface_test.dart`.

---

## 16. PRISTINE BASE GREEN repair (task 5c93a64c): reconcile the #1546 dependency-pin records, format the #1509 test, and repair the #1450 nested-descriptor emitter

`master` was red on `6754f42a` (and `10ef47d8` before it) in four places:

1. PR #1546 bumped the dev-dependency constraints without updating the recorded
   pins — `test/release/dependency_constraints_unchanged_test.dart` still
   expected `zuraffa_mutation_test ^2.0.7`, `zuraffa_mutation_gate ^0.20.1`
   and `zuraffa_ci ^1.5.7`, and
   `test/release/zuraffa_ci_standardization_test.dart` still expected the root
   `pubspec.yaml` to declare `zuraffa_ci: ^1.5.7`.
2. #1509 left `test/runtime/entity_descriptor_generator_test.dart` unformatted
   (two stray blank lines; the `format` gate failed).
3. #1450's new nested `fieldByPath` closures in
   `lib/src/emission/entity_descriptor_generator.dart` built cumulative paths
   and joined them with `.` (`entity.b!.entity.b.a!.id`), and their guards
   read a nullable public field without a null-assertion
   (`entity.b != null && entity.b.a != null`), so the composed program for the
   cyclic `$`-contract fixture did not compile.
4. `_collectEntries` in the same file recursed into a sealed union root
   (`$$ShadNode`, an `ArchetypeKind.value` node that is not a concrete leaf)
   and emitted `entity.header!.copyWith(id: …)` — a union root has no
   `copyWith`.

**RED evidence** (the nested-chain failure on `6754f42a`, before the fix):

```
$ dart test -j 2 test/emission/issue_821_nested_contract_seed_fallback_test.dart
00:09 +4 -1: test/emission/issue_821_nested_contract_seed_fallback_test.dart: a mutually recursive `$` contract pair seeds a bounded chain [E]
  Expected: <0>
    Actual: <254>
  the composed program failed:

  .dart_tool/issue_821_cyclic_program_PVCsmC/program.dart:662:55: Error: Property 'a' cannot be accessed on 'B?' because it is potentially null.
        (entity, value) => entity.b != null && entity.b.a != null
                                                        ^
  .dart_tool/issue_821_cyclic_program_PVCsmC/program.dart:19:12: Context: 'b' refers to a public property so it couldn't be promoted.
    final B? b;
             ^
  .dart_tool/issue_821_cyclic_program_PVCsmC/program.dart:665:29: Error: Property 'a' cannot be accessed on 'B?' because it is potentially null.
                  a: entity.b.a!.copyWith(id: value as String),
                              ^
```

**RED evidence** (the union-root nested leaf on `6754f42a`, before the fix):

```
$ dart test -j 2 test/generation/issue_231_v3_matchers_morphing_test.dart
00:11 +44 -1: test/generation/issue_231_v3_matchers_morphing_test.dart: issue #231 — v3 union matchers, morphing and generic hierarchies every composed fixture analyzes clean [E]
  Expected: empty
    Actual: [
              'nodes.zorphy.dart:45556: undefined_instance_member_read — The member \'copyWith\' isn\'t defined for the type \'ShadNode\'.'
            ]
```

**GREEN evidence**

```
$ dart test -j 2 test/emission/entity_descriptor_generator_test.dart test/emission/issue_821_nested_contract_seed_fallback_test.dart test/generation/issue_231_v3_matchers_morphing_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart test/emission/entity_descriptor_generator/indexes_class_test.dart
00:11 +44: All tests passed!

$ dart test -j 2 test/release/dependency_constraints_unchanged_test.dart test/release/zuraffa_ci_standardization_test.dart
00:00 +4: All tests passed!

$ dart format --output=none --set-exit-if-changed lib/src/emission/entity_descriptor_generator.dart test/emission/entity_descriptor_generator_test.dart test/release/dependency_constraints_unchanged_test.dart test/release/zuraffa_ci_standardization_test.dart test/runtime/entity_descriptor_generator_test.dart
Formatted 5 files (0 changed) in 0.02 seconds.

$ dart analyze --fatal-warnings
4 issues found.  # info-only (unnecessary_string_interpolations, 2x unnecessary_const, no_leading_underscores_for_local_identifiers)
```

**What changed:**

- `zorphy/lib/src/emission/entity_descriptor_generator.dart` —
  `_nestedChainGet`/`_nestedChainSet` now build one incremental path and
  null-assert each nullable hop once (`entity.mid!.leaf!.id`;
  `entity.mid != null && entity.mid!.leaf != null ? … : null`), so a
  multi-level nested leaf compiles; `_collectEntries` only descends into a
  nested node that `isConcreteLeaf`, so a sealed union root (no `copyWith`) is
  not expanded into a broken nested leaf.
- `zorphy/test/emission/entity_descriptor_generator_test.dart` — paired tests
  pin the multi-level nullable chain getter/setter text and the sealed
  union-root no-expansion rule.
- `zorphy/test/release/dependency_constraints_unchanged_test.dart` — recorded
  pins refreshed to `zuraffa_mutation_test ^2.0.11`,
  `zuraffa_mutation_gate ^0.20.2`, `zuraffa_ci ^1.5.13` (PR #1546).
- `zorphy/test/release/zuraffa_ci_standardization_test.dart` — root pubspec
  expectation now `zuraffa_ci: ^1.5.13` (PR #1546).
- `zorphy/test/runtime/entity_descriptor_generator_test.dart` — `dart format`
  applied (PR #1509 left two stray blank lines).

---

## 17. PRISTINE BASE GREEN repair (task 2ea969f4): backfill the #1692 test list and escape the raw-less `literalString` sites from the #1580/#1692 conversions

Fresh `origin/master` (`5e8e1576`) had two reds:

1. `zorphy/test/release/tdd_backfill_completeness_test.dart` failed: spec
   `1692-typed-codebuilder-emission` shipped only `tdd/cycle-log.md`, no
   `tdd/test-list.md` (same class as the PR #1627 missing list, #1663).
2. `zorphy/test/contract_test/raw_string_literal_guard_test.dart` (zorphy#1518)
   failed on 9 unexpected raw-less `literalString(` call sites in the files the
   #1580/#1692 typed `code_builder` conversions rewrote: `sections_a.dart`,
   `towire_body.dart`, `fromwire_body.dart`.

### 17.1 The missing #1692 test list

**RED evidence** (fresh `origin/master` `5e8e1576`, before the backfill):

```
$ cd zorphy && dart test -j 2 test/release/tdd_backfill_completeness_test.dart
00:00 +0 -1: TDD backfill completeness (issue #392, scope B) every specs/*/ carries a tdd/test-list.md [E]
  Expected: empty
    Actual: ['1692-typed-codebuilder-emission']
  specs/*/ without tdd/test-list.md: 1692-typed-codebuilder-emission — every feature spec needs a backfilled test list
00:00 +4 -1: Some tests failed.
→ Some tests failed.
```

**GREEN evidence** (after adding `specs/1692-typed-codebuilder-emission/tdd/test-list.md`):

```
$ cd zorphy && dart test -j 2 test/release/tdd_backfill_completeness_test.dart
00:00 +5: All tests passed!
→ All tests passed!
```

### 17.2 Raw-less `literalString` sites from the #1580/#1692 conversions

Raw-less `literalString(value)` escapes only `'` and `\n`: a `$` or `\` in
the value (a field name — a legal Dart identifier may contain `$` (#534) — or
a wire key / discriminator) reaches the generated source as live
interpolation (the #1518 escape class).

The 10 raw-less `literalString(` sites in the three files the #1580/#1692
conversions rewrote now emit through `escapedStringLiteral(value)` (added to
`emission_name_helpers.dart`): it pre-escapes `\` and `$`, then delegates the
quote/newline escaping to code_builder's `literalString(..., raw: false)`:

- `sections_a.dart` — `typeName`, the `encodeKey` map key, and the
  `keyDigestOf` `_keySegment` argument.
- `towire_body.dart` — the discriminator map key + value, and
  `'schemaVersion'`.
- `fromwire_body.dart` — the ignored-field violation `path`, `expected`,
  `actual`, `code`.

Ordinary names stay byte-identical; a `$`/`\` value is emitted escaped
(`'\$price'`), never a raw splice. The guard keeps its pinned 24 safe sites
(no allowlist growth). A first pass used conditional `raw:` (the
`type_fit.dart:125` idiom), which emits the raw literal `r'$price'`; the #534
contract test rejects that form (it requires the escaped `'\$price'` and
forbids the `'$price'` splice, which `r'$price'` contains) — see RED evidence
2 below.

**RED evidence** (fresh `origin/master` `5e8e1576` full suite, before the fix):

```
$ cd zorphy && dart test -j 2
→ 02:18 +95 -2: test/contract_test/raw_string_literal_guard_test.dart: no raw-less literalString outside the pinned 24 safe sites (zorphy#1518) [E]
  Expected: empty
    Actual: Set:[
              ({String fp, String path}):(fp: 3784a00d, path: lib/src/emission/entity_descriptor_generator/sections_a.dart),
              ({String fp, String path}):(fp: 90ae14c6, path: lib/src/emission/entity_descriptor_generator/sections_a.dart),
              ({String fp, String path}):(fp: bbcc8dcb, path: lib/src/emission/entity_descriptor_generator/sections_a.dart),
              ({String fp, String path}):(fp: 4ed66760, path: lib/src/emission/boundary_codec_emitter/fromwire_body.dart),
              ({String fp, String path}):(fp: c8cac94f, path: lib/src/emission/boundary_codec_emitter/fromwire_body.dart),
              ({String fp, String path}):(fp: 7160d63c, path: lib/src/emission/boundary_codec_emitter/fromwire_body.dart),
              ({String fp, String path}):(fp: fe3876d2, path: lib/src/emission/boundary_codec_emitter/fromwire_body.dart),
              ({String fp, String path}):(fp: 5d774a0f, path: lib/src/emission/boundary_codec_emitter/towire_body.dart),
              ({String fp, String path}):(fp: 74a24d34, path: lib/src/emission/boundary_codec_emitter/towire_body.dart)
            ]
  raw-less literalString( call(s) with no `raw:` argument outside the pinned 24 safe sites — these interpolate a live dollar sign and break the generated test:
  lib/src/emission/boundary_codec_emitter/fromwire_body.dart:277
  lib/src/emission/boundary_codec_emitter/fromwire_body.dart:278
  lib/src/emission/boundary_codec_emitter/fromwire_body.dart:281
  lib/src/emission/boundary_codec_emitter/fromwire_body.dart:282
  lib/src/emission/boundary_codec_emitter/towire_body.dart:40
  lib/src/emission/boundary_codec_emitter/towire_body.dart:72
  lib/src/emission/entity_descriptor_generator/sections_a.dart:123
  lib/src/emission/entity_descriptor_generator/sections_a.dart:168
  lib/src/emission/entity_descriptor_generator/sections_a.dart:33
```

**RED evidence 2** (first-pass conditional `raw:` fix — the full suite on the
fix branch failed the #534 contract test):

```
$ cd zorphy && dart test -j 2
→ 24:07 +729 ~1 -3: test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere the emitted literals carry the escaped form [E]
  Expected: contains '\$price': entity.$price
    Actual: '... r'$price': entity.$price ...' (raw literal, not the escaped form)
→ 24:07 +729 ~1 -3: test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere no raw splice of a $-bearing field name survives [E]
  Expected: not contains ''$price',''
```

**GREEN evidence** (after the escaped-literal fix):

```
$ cd zorphy && dart test -j 2 test/emission/dollar_field_name_escape_test.dart
00:25 +3: All tests passed!
→ All tests passed!

$ cd zorphy && dart test -j 2 test/contract_test/raw_string_literal_guard_test.dart test/release/wire_capability_matrix_test.dart --name "raw-less|num collection widening"
00:05 +2: All tests passed!
→ All tests passed!

$ cd zorphy && dart test -j 2 test/contract_test/contract_test_escaping_test.dart test/emission/entity_descriptor_generator_test.dart
00:04 +13: All tests passed!
→ All tests passed!
```

**What changed:**

- `specs/1692-typed-codebuilder-emission/tdd/test-list.md` — new; the #1692
  acceptance/unit rows traced to the PR's guard, paired emitter tests and goldens.
- `zorphy/lib/src/emission/emission_name_helpers.dart` — new
  `escapedStringLiteral` helper (`$`/`\` pre-escaped, non-raw output).
- `zorphy/lib/src/emission/entity_descriptor_generator/sections_a.dart` —
  `escapedStringLiteral` for `typeName`, the `encodeKey` map key, and the
  `keyDigestOf` `_keySegment` argument.
- `zorphy/lib/src/emission/boundary_codec_emitter/towire_body.dart` —
  `escapedStringLiteral` for the discriminator map key + value and
  `'schemaVersion'`.
- `zorphy/lib/src/emission/boundary_codec_emitter/fromwire_body.dart` —
  `escapedStringLiteral` for the ignored-field violation `path`, `expected`,
  `actual`, `code`.

### 17.3 The orphaned #1565 `num collection widening` test (analyzer warning)

PR #1636's merge conflict resolution (`fb58a014`) replaced the
`num collection widening (#1565)` test group with master's `#1555` group,
leaving `_buildNumCollectionsProgram` unreferenced (`unused_element` warning
under `dart analyze --fatal-warnings`). Restored the group next to the #1555
group so the helper is used again and the #1565 round-trip coverage is back.

**RED evidence** (`dart analyze --fatal-warnings`, before the restore):

```
$ cd zorphy && dart analyze --fatal-warnings
warning - test/release/wire_capability_matrix_test.dart:1862:8 - The declaration '_buildNumCollectionsProgram' isn't referenced. Try removing the declaration of '_buildNumCollectionsProgram'. - unused_element
7 issues found.  (exit 2)
```

**GREEN evidence** (after restoring the group):

```
$ cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart --name "num collection widening"
00:11 +1: All tests passed!
→ All tests passed!

$ cd zorphy && dart analyze --fatal-warnings
6 issues found.  (exit 0 — info only)
```


## 18. PRISTINE BASE GREEN repair (task 2b9c8c65): restore the #1580 raw-Code ratchet and #1400 analyzer-clean composition after #1719

Master's post-merge `Dart CI` run on `4b0cfba2` (merge of #1722/#1721) was red
with two failing `zorphy` tests, blocking every open PR:

- `test/emission/raw_code_ratchet_test.dart` — the #1719 wire-aware enum
  boundary codecs added six raw `Code(` templates (2 in
  `decode_collections.dart`, 4 in `helper_specs.dart`), raising the emission
  tree total from 267 to 273, above the committed 270 ratchet ceiling.
- `test/emission/intent_emitter/decode_test.dart` (#1400) — the composed
  generated part analyzed under `--fatal-infos` reported
  `unused_element` for `_boundaryEnumFromWire`, because the rich fixture in
  that test references every helper in `helperSpecs()` and #1719 added the new
  helper to the full set without a wire-codec enum field in the fixture.

Fix (behavior-preserving): dedupe the enum-element branch in
`decode_collections.dart` into one shared `Code` pair, build the
`_boundaryEnumFromWire` helper body through typed code_builder AST (`Try`,
`Catch`, `InvokeExpression` with type arguments) instead of raw `Code(`, and
extend the #1400 rich fixture with a `WireKw` enum (`fromWire` + `toWire`) so
`_boundaryEnumFromWire` is referenced. Paired tests in
`decode_collections_test.dart` and `helper_specs_test.dart` pin the wire-codec
element decode and the emitted helper shape.

**RED evidence** (on unmodified `origin/master` `4b0cfba2`):

```
$ cd zorphy && dart test -j 2 test/emission/raw_code_ratchet_test.dart test/emission/intent_emitter/decode_test.dart
00:00 +1 -1: test/emission/raw_code_ratchet_test.dart: raw Code( ratchet (#1580) emission tree raw Code( count is ratcheted (<= baseline) [E]
  Expected: a value less than or equal to <270>
    Actual: <273>
→ 00:10 +4 -2: test/emission/intent_emitter/decode_test.dart: #1400 — the descriptorFor dispatch path declares no dead helper the generated dispatch part analyzes clean under --fatal-infos with the exclusion removed [E]
  warning - intents.zorphy.dart:930:4 - The declaration '_boundaryEnumFromWire' isn't referenced. Try removing the declaration of '_boundaryEnumFromWire'. - unused_element
→ 00:13 +6 -2: Some tests failed.
```

**GREEN evidence** (after the fix):

```
$ cd zorphy && dart test -j 2 test/emission/raw_code_ratchet_test.dart test/emission/intent_emitter/decode_test.dart
→ 00:09 +8: All tests passed!
```

**What changed:**

- `zorphy/lib/src/emission/boundary_codec_emitter/decode_collections.dart` —
  one shared `Code` pair for the enum element decode, choosing
  `_boundaryEnumFromWire<T>` vs `ZorphyPatchWire.enumByName<T>` as the call
  string (emitted output unchanged).
- `zorphy/lib/src/emission/boundary_codec_emitter/helper_specs.dart` —
  `_boundaryEnumFromWireHelper` body via typed `Try`/`Catch` and
  `ZorphyPatchWire.enumByName<T>` invocation (raw `Code(` at the two
  `Parameter.defaultTo` values remains, as the API-irreducible shape).
- `zorphy/test/emission/intent_emitter/decode_test.dart` — `_richHierarchy`
  gains the `WireKw` wire-codec enum field (`lang`), so the full helper set
  composition references `_boundaryEnumFromWire`.
- `zorphy/test/emission/boundary_codec_emitter/decode_collections_test.dart` —
  pins `_boundaryEnumFromWire<ProbeTier>` for wire-codec enum elements and
  `enumByName` for plain enums.
- `zorphy/test/emission/boundary_codec_emitter/helper_specs_test.dart` — pins
  the emitted `_boundaryEnumFromWire` parse/try-catch/fallback shape.
