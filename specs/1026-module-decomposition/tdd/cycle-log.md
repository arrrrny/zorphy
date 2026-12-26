# 1026 — module decomposition: TDD cycle log

Feature: decompose the nine > 1,000-LOC sources named by #1026 into modules of
at most 350 LOC, keeping every existing suite green.

These cycles are behaviour-preserving moves: no source semantics change, so the
falsifiable claim is "the module ceiling is now enforced and the suites still
pass". The release test `zorphy/test/release/module_size_test.dart` is the
executable form of the ceiling; it was run against the base tree first (RED) and
this branch second (GREEN).

---

## Cycle 1 — `zorphy_annotation/lib/src/patch.dart` (1,257 -> 144 + 5 parts)

Moved `PatchValue`/`PatchNested`, the list/map ops and the list/map deltas into
`part` files of one library (`patch.dart` keeps `Patch`, the algebra and the
shared equality helpers).

An intermediate attempt moved `Patch` itself into a part, which the deprecation
release guard reads by source path:

**RED evidence** (commands run):

```
$ cd zorphy_annotation && dart test -j 2 test
  → `00:01 +261 -1: Some tests failed.`
Failing tests:
  test/deprecation_notices_test.dart: deprecation notices Patch names its replacement and its removal version
```

`Patch` stayed in `lib/src/patch.dart`; the same command then reported green:

```
$ cd zorphy_annotation && dart test -j 2 test
00:01 +262: All tests passed!
```

## Cycle 2 — `zorphy/lib/src/parser/hierarchy_resolver.dart` (831 + parts)

Split the main file and its two parts into seven parts of 122-337 LOC. Private
static helpers became top-level functions in parts; the eight qualified
`HierarchyResolver._x` call sites in the existing parts were rewritten to the
bare names.

```
$ cd zorphy && dart test -j 2 test/parser test/runtime/hierarchy_resolver_evaluated_test.dart
01:39 +148: All tests passed!
```

## Cycle 3 — `zorphy/lib/src/emission/polymorphic_patch_emitter.dart` (648 + 770 + 510)

Split each file into parts of 87-308 LOC. Public stages (`emitRoot`,
`buildSubtypeClass`, …) live in public extensions because a private extension
is not applicable outside the library; statics referenced from extensions were
qualified.

```
$ cd zorphy && dart test -j 2 test/emission/polymorphic_patch_emitter_test.dart test/runtime/polymorphic_patch_test.dart test/runtime/patch_wire_generation_guard_test.dart
00:01 +33: All tests passed!
```

## Cycle 4 — `zorphy/lib/src/emission/polymorphic_class_emitter.dart` (2,392)

Split into 15 modules of 53-316 LOC (main keeps the class shell, fields and the
public static API; instance stages are extensions; private statics are
top-level functions in parts).

```
$ cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter_test.dart test/emission/archetype_composer_test.dart ...
  → `00:33 +68 -1: Some tests failed.`
Failing tests:
  test/golden/entity_and_value_golden_test.dart: @ZorphyEntity — single level the root is a sealed class implementing the entity archetype base
```

This failure reproduces on a worktree of unmodified `origin/master`
(`9fd3280a`), so it pre-dates this change; every other test in the slice
passed.

## Cycle 5 — `zorphy/lib/src/emission/boundary_codec_emitter.dart` (2,449)

Split into 12 modules of 92-319 LOC plus a 300-LOC facade.

```
$ cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart test/golden/boundary_codec_golden_test.dart ... 
00:16 +74: All tests passed!
```

## Cycle 6 — `zorphy/lib/src/emission/mock_fixture_emitter.dart` (1,289)

Split into seven modules of 132-340 LOC.

```
$ cd zorphy && dart test -j 2 test/golden/mock_data_golden_test.dart test/golden/mock_data_compile_test.dart test/generation/polymorphic_mock_data_test.dart test/archetypes/zorphy_mock_edge_cases_test.dart test/golden/polymorphic_patch_golden_test.dart
00:09 +63: All tests passed!
```

## Cycle 7 — `zorphy/lib/src/migration/v3_codemod.dart` (1,165)

Split into seven modules of 68-301 LOC; the AST carriers and the two visitors
moved to `codemod_ast.dart`.

The first cut of this split dropped the `trustBoundaryTodo` constant (it sat
between two kept line ranges), so the codemod emitted the literal text
`V3Codemod.trustBoundaryTodo` instead of the TODO marker:

**RED evidence** (commands run):

```
$ cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart test/migration/migrate_v3_test.dart test/migration/applied_multi_entity_migration_test.dart test/runtime/v3_codemod_survivors_test.dart test/runtime/migrate_v3_runner_test.dart
  → `01:20 +162 -7: Some tests failed.`
```

The constant was restored to the library file and the same command ran green:

```
$ cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart test/migration/migrate_v3_test.dart test/migration/applied_multi_entity_migration_test.dart test/runtime/v3_codemod_survivors_test.dart test/runtime/migrate_v3_runner_test.dart
  → `01:39 +169: All tests passed!`
```

Lesson: a line-range move must be checked against the member list, not eyeballed
— and a "clean master" comparison made with `git stash` is invalid once the
suspect change is already committed on the branch; use a worktree of the base.

## Cycle 8 — `zorphy/lib/src/cli/services/project_validator.dart` (987)

Split into eight modules of 61-180 LOC.

```
$ cd zorphy && dart test -j 2 test/validate_test.dart test/cli/typed_exception_handling_test.dart
00:02 +33: All tests passed!
```

## Cycle 9 — `zorphy/lib/src/emission/entity_descriptor_generator.dart` (1,125)

Split into ten modules of 36-278 LOC. The 459-LOC `_buildDescriptorClass`
cascade was cut at `c.methods.add(` statement boundaries into three extracted
sections that take the locals they close over as named parameters.

```
$ cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart test/emission/entity_descriptor_test.dart test/runtime/entity_descriptor_generator_test.dart test/runtime/entity_descriptor_evaluated_test.dart
01:14 +25: All tests passed!
```

## Cycle 10 — the ceiling itself

`zorphy/test/release/module_size_test.dart` asserts every module of the nine is
at most 350 lines. Run against a worktree of `origin/master` it fails on 13
oversized files:

**RED evidence** (commands run):

```
$ git worktree add /tmp/...-red origin/master && cp zorphy/test/release/module_size_test.dart /tmp/...-red/zorphy/test/release/
$ cd /tmp/...-red/zorphy && dart pub get && dart test test/release/module_size_test.dart
  zorphy/lib/src/emission/polymorphic_class_emitter.dart: 2392
  zorphy/lib/src/emission/boundary_codec_emitter.dart: 2449
  zorphy/lib/src/emission/polymorphic_patch_emitter.dart: 648
  zorphy/lib/src/emission/polymorphic_patch_emitter/wire_stage.dart: 510
  zorphy/lib/src/emission/polymorphic_patch_emitter/member_stage.dart: 770
  zorphy/lib/src/parser/hierarchy_resolver.dart: 831
  zorphy/lib/src/parser/hierarchy_resolver/resolve_phases.dart: 452
  zorphy/lib/src/parser/hierarchy_resolver/node_reader.dart: 685
  zorphy/lib/src/emission/mock_fixture_emitter.dart: 1289
  zorphy/lib/src/migration/v3_codemod.dart: 1165
  zorphy/lib/src/emission/entity_descriptor_generator.dart: 1125
  zorphy/lib/src/cli/services/project_validator.dart: 987
  zorphy_annotation/lib/src/patch.dart: 1257
  → `00:00 +0 -1: Some tests failed.`
```

On this branch the same test passes:

```
$ cd zorphy && dart test -j 2 test/release/module_size_test.dart
00:00 +1: All tests passed!
```

## Cycle 11 — the mutation ladder is green on this branch

`scripts/mutation_test_command.sh` is the two-command ladder every sweep uses
(pure-unit suite first, analyzer-tagged suites only for its survivors). It was
red on this branch while the decomposed `v3_codemod.dart` was missing the
`trustBoundaryTodo` constant; after restoring it the ladder runs both commands
to green:

```
$ cd zorphy && bash ../scripts/mutation_test_command.sh
01:22 +1479: All tests passed!   # dart test -j 2 --exclude-tags analyzer test/runtime
00:21 +33: All tests passed!     # dart test -j 2 --tags analyzer test/runtime
```

The ladder's trailing format check then flagged one file, which is fixed in
`e7f2ef66`:

```
$ dart format --output=none --set-exit-if-changed <scoped files>
Changed lib/src/migration/v3_codemod.dart
```

One migration test fails in this environment for a reason unrelated to the
branch: `applied_multi_entity_migration_test.dart` shells out to `dart pub get`
in a fixture, and pub.dev answered `Saved credential … requires environment
variable named "DART_PUB_TOKEN" but not defined` (exit 65). The same failure
reproduces without any branch change.

## Cycle 12 — zorphy_migrator/lib/src/cli.dart: 41 survivors -> 0

**RED evidence** (one-file sweep, 90 mutants, judge `dart test -j 2
test/migration_test.dart --plain-name CLI`):

```
Mutations 90 | Undetected 41 | Undetected% 45.56% | Quality Rating D
```

The survivors were argument-parsing branches, usage/help text, the
generated/shared-part skip predicates, the dot-directory skip, the report
notes, and the diff-printing guard.

**Killing tests** (`zorphy_migrator/test/migration_test.dart`, CLI group now 25
tests, with a `_CapturedStdout` installed through `IOOverrides` so the CLI's own
`stdout`/`stderr` writes are asserted):

- exact `--help` block and the exact usage line for a missing/unknown
  subcommand, plus the parser message on an unknown flag;
- "No migratable Dart files" for an empty target, a non-Dart target, a
  `.g.dart` source, a source under a dot directory, and a shared `part of`
  file;
- single-file targets migrate; the no-models warning text is pinned;
- dry-run prints the unified diff, `--apply` prints none;
- report rows: converted count, `@ExchangeableObject` / `@ExchangeableEnum`
  notes, fork-codegen next steps only for exchangeable sources, and the
  manual-summary ternary with and without `--report`.

Three survivors were equivalent mutants, simplified out instead of
allowlisted: the package-root `test/`/`integration_test/` roots were already
inside the recursive walk, and `!apply` was implied by `diffs` being filled
only on the dry-run path. The analysis-error arm had no portable trigger, so
the detection call is now a replaceable `detectModels` seam (the same fix
`specs/440` recorded for `migrate_v3_runner.dart`), and a throwing override pins
the message and exit code.

**GREEN evidence** (same one-file sweep, final tree):

```
Mutations 81 | Undetected 0 | Undetected% 0.00% | Quality Rating A
Success: true
```

The file is promoted into `zorphy_migrator/mutation-scope.xml`,
`mutationBacklogBudget` drops 14 -> 13, and its row is in
`zorphy/mutation-swept.txt`.

## Cycle 13 — zorphy_migrator/lib/src/rewriter.dart: 2 survivors -> 0

**RED evidence** (one-file sweep, 55 mutants, judge
`dart test -j 2 test/rewriter_test.dart`): `Undetected 2` at
`table[i + 1][j] >= table[i][j + 1]` (the LCS tie-break) and at the hunk
`stop` bound.

Two assertions added: a tie that must prefer the deletion (so the matched line
survives) and a change two lines before the tail, where a smaller stop bound
runs past the op list. The second reproduces as
`RangeError (end): Invalid value: Not in inclusive range 0..6: 7`.

**GREEN evidence** (same one-file sweep): `Mutations 55 | Undetected 0 |
Quality Rating A | Success: true`.

Promoted into `zorphy_migrator/mutation-scope.xml`, budget 13 -> 12, ledger row
added.

## Cycle 14 — zorphy/lib/json_to_entity.dart: backlog entry -> promoted, 0 survivors

**RED evidence**: the source had no asserting test at all, so it sat in
`zorphy/mutation-sweep-backlog.txt` with 41 ungraded mutants
(`zorphy/lib/json_to_entity.dart	all-file rollout backlog: 41 measured mutants,
unswept until they are killed (#822)`). No sweep could grade it: a mutant in
an untested file is undetected by definition.

`zorphy/test/json_to_entity_test.dart` (17 tests) now pins `parse` (primitives,
DateTime inference, nullability from a null value and from a trailing `?`,
nested objects, `prefixNested: false`, lists of objects and of primitives),
`_singularize` (ies/es/s/plain), `_toPascal` (separators and empty segments) and
`Field.fullType`.

**GREEN evidence** (one-file sweep, judge
`dart test -j 2 test/json_to_entity_test.dart`):

```
Mutations 41 | Undetected 0 | Undetected% 0.00% | Quality Rating A
Success: true
```

Promoted into `zorphy/mutation-scope.xml` (mass 41 in
`zorphy/mutation-weights.txt`), removed from the backlog,
`mutationBacklogBudget` drops 12 -> 11, and its row is in
`zorphy/mutation-swept.txt`.

## Cycle 15 — post-merge re-split: the ceiling still holds

**RED evidence** (`dart test test/release/module_size_test.dart`, after merging
`origin/master` into the branch and porting its newer code into the split):

```
#1026 decomposes the nine monoliths to <= 350 LOC per file; these grew back:
zorphy/lib/src/emission/mock_fixture_emitter.dart: 370
zorphy/lib/src/migration/v3_codemod.dart: 578
```

**GREEN evidence**: the `@JsonKey` bridge moved to
`v3_codemod/codemod_json_key.dart` (top-level members; the public
`V3Codemod.jsonAnnotationImportUri` stays on the class) and `uuidSeed` moved to
`mock_fixture_emitter/fixture_helpers.dart`:

```
00:00 +1: All tests passed!    (module_size_test.dart)
dart analyze lib/src/migration lib/src/emission/mock_fixture_emitter*
No issues found!
```

## Cycle 16 — shared_part_builder cache: reshape until observable

**RED evidence** (mutation sweep of `zorphy/lib/src/shared_part_builder.dart`,
45 mutants): 9 undetected, every one in the IR / parsed-library cache
bookkeeping:

```
FAILED: 9/45 (20.00%) mutations were not detected!
line 201: if (session == null)                    -> if (session != null)
line 202: if (!identical(root, _irCacheRoot))     -> if (!(!identical(...)))
line 207: else if (!identical(session, _irCacheSession)) -> negated
line 223: key == null ? null : _parsedLibraries() -> key != null ? null : ...
line 229: _irCache.length >= _irCacheLimit        -> == and >
line 255: _libraryIrCache.length >= _libraryIrCacheLimit -> ==, > and negated
```

**GREEN evidence** (`dart test -j 2 test/parser/shared_part_builder_cache_test.dart`):

```
00:23 +9: All tests passed!
```

The invalidation runs through one pure `_cacheValidFor(session, root, previous)`
predicate keyed by the analysis session (or by the root when sessionless), and
the cache bounds are test-visible through `SharedPartCacheDebug`, so each
survivor's boundary (`==` vs `>=` vs `>`, the null-key parse branch, the
negated identity and the session-key ternary) is asserted directly instead of
being an unobservable equivalent.

## Cycle 17 — part_directive_cleaner: 13 survivors, each a dead guard or an untested edge

**RED evidence** (mutation sweep of
`zorphy/lib/src/migration/part_directive_cleaner.dart`, 108 mutants): 13
undetected.

```
FAILED: 13/108 (12.04%) mutations were not detected!
line  77: super.visitAnnotation(node) removed (dead call: Annotation has no
          nested Annotation child)
line 120-122: changed's four `||` junctions
line 197: declaredZorphyPart || keptZorphyPart != null || zorphyParts.isNotEmpty
line 230: zorphyName != null && zorphyParts.isNotEmpty && keptZorphyPart == null
line 237: ownsJsonPart && keptZorphyPart == null
line 282/284/287: _pastTrailingNewline's bounds checks
line 343/345: _insertionOffset's shift arithmetic
```

**GREEN evidence** (`dart test -j 2 test/migration/part_directive_cleaner_test.dart`):

```
00:01 +30: All tests passed!
```

Reshaped rather than excluded, per AGENTS.md rule 8: the dead
`super.visitAnnotation` call is deleted; `hasZorphyPart` is the declared flag
(every `.zorphy.dart` directive sets it, so the other disjuncts were
unobservable); the restore decision is nested under one `keptZorphyPart == null`
guard; `_pastTrailingNewline` is two bound-checked advances. New tests pin each
`changed` field alone, the stale-part `.g.dart` block, restore suppression,
multi-removal insertion offset, and EOF / CR-at-EOF removal.

## Cycle 18 — codemod_json_key: an interpolation bug the sweep caught

**RED evidence** (`dart test test/migration/v3_codemod_test.dart`, before the fix):

```
V3Codemod.transform @JsonKey bridge (#1069) a remaining non-Zorphy @JsonKey gains the explicit import [E]
  Expected: contains 'import 'package:json_annotation/json_annotation.dart';'
  Actual: 'import 'V3Codemod.jsonAnnotationImportUri';'
```

Six bridge tests failed: `'$V3Codemod.jsonAnnotationImportUri'` interpolates only
the class and leaves the member literal. Fixed to
`'${V3Codemod.jsonAnnotationImportUri}'` in both the import insert and the
part-file TODO.

**GREEN evidence**:

```
dart test -j 2 test/migration/v3_codemod_test.dart   → 00:00 +50: All tests passed!
mutation sweep of lib/src/migration/v3_codemod/codemod_json_key.dart
  → Mutations 71 | Undetected 0 | Quality Rating A
```

The one survivor the first sweep found was a swap of two identical
`offset` arguments in `replaceRange(offset, offset, text)`; the insert now
splices substrings, so the mutation is observable. The file is promoted into
`zorphy/mutation-scope.xml` with weight 71.

## Cycle 19 — version_checker: reachable HTTP path and subsumed guards

**RED evidence** (mutation sweep of
`zorphy/lib/src/cli/services/version_checker.dart`): 25 undetected, in three
families: the fallback version scan edges, the prerelease tie-break, and the
real-HTTP branch (`_doFetchJson`), which every test bypassed through the
injected `fetchJson`.

**GREEN evidence** (`dart test -j 2 test/cli/services/version_checker_test.dart`):

```
00:00 +42: All tests passed!
```

Two guards were provably subsumed and removed (AGENTS.md rule 8): the
`versions.isNotEmpty` half of the fallback guard (an empty list returns null
either way) and the both-prerelease-null early return (the next branch already
answers null null). New tests pin the empty-version-string skip, the
`+`-suffix classification as prerelease for both filters, whole-string
prerelease identifiers, the injected fetcher's ten-second budget, and the real
HTTP path against a loopback server (exact User-Agent/Accept headers, parsed
body, and a non-200 answer reported with its status).

## Cycle 20 — zorphy_contract_extractor: a sweep invalidated mid-run, then 38 survivors reshaped away

**RED evidence** (mutation sweep of
`zorphy/lib/src/contract_test/zorphy_contract_extractor.dart`, valid run):

```
Mutations 197 | Undetected 38 (19.29%) | Timeouts 0 | Success false
```

The first sweep reported 197/197, but it was **invalid**: the asserting test
was edited one minute AFTER the sweep started (`00:43` vs `00:42`), so the
baseline ran the old file while every mutant ran the new one, which did not
compile (`LibraryElement` had no analyzer import) and therefore "killed" every
mutant. A sweep is only evidence when its test file is frozen for the whole
run. The re-run with the fixed, frozen test exposed the 38 real survivors:
chained `||` guards whose operands were mutually exclusive, `args.isNotEmpty` /
`args.length >= 2` branches, duplicated archetype-lookup loops, and a redundant
import filter.

**GREEN evidence**:

```
dart test -j 2 test/contract_test/zorphy_contract_extractor_test.dart  → 00:02 +23: All tests passed!
dart test -j 2 test/contract_test                                    → 00:08 +100: All tests passed!
mutation sweep of lib/src/contract_test/zorphy_contract_extractor.dart
  → Mutations 153 | Undetected 0 | Quality Rating A
```

Reshaped rather than excluded (AGENTS.md rule 8): the field and union-member
filters are one guard per line (`name.isEmpty`, `hashCode`, `runtimeType`,
`seen.add`), container branches test `args.length == 1` / `== 2`, the two
archetype-lookup loops are one fragments loop (the primary fragment is one of
`library.fragments`), and `_recordImport` no longer duplicates the
`_sortedImports` filter. New tests pin container classification (real
List/Set/Map plus a foreign generic), shadowed container names against an
override, `JsonKey` rename rules, union implementer filtering, same-library
import suppression, override-based unresolved lookup, part-file archetype
lookup, and annotated-declaration precedence.

## Cycle 21 — entity_creator: a stale sweep, then three survivors reshaped away

**RED evidence**: the first re-sweep of
`zorphy/lib/src/cli/entity_creator.dart` was stale (the test file had been
edited after the sweep started) and reported `Mutations 126 | Undetected 35`.
Re-running against the frozen tests left three real survivors:

1. `subtype.replaceAll('$', '')` in `generateInlineSubtypes` was an
   equivalent intermediate: `_formatClassName` already strips `$`, so no
   mutation of that line is observable. Removed the line and pass the raw
   subtype to `_formatClassName`.
2. `insertPosition = openBrace < 0 ? classMatch.end : openBrace + 1` could
   flip `+ 1` to `- 1`: the old test compared indices that no longer matched
   under the mutant. The field was also being inserted inside the FIRST
   METHOD BODY when no getter existed. Now anchored at `classMatch.end`, and
   the test asserts the field precedes the method plus parses cleanly.
3. The identifier regex's `[0-9]` char class accepted `+` under mutation; the
   old principal-key test was rejected downstream anyway, so it could not
   tell. A new index-component test (`id+`) is rejected by the identifier
   gate ALONE; verified the test fails under the temporary mutant.

**GREEN evidence**:

```
dart test -j 2 test/cli/entity_creator_emission_test.dart  → 00:00 +41: All tests passed!
mutation sweep of lib/src/cli/entity_creator.dart
  → Mutations 125 | Undetected 0 | Quality Rating A
test/release/mutation_scope_inventory_test.dart + entity tests → 00:05 +52: All tests passed!
```

Promoted into `mutation-scope.xml` / `mutation-swept.txt`, removed from
`mutation-sweep-backlog.txt`, backlog budget 2 → 1. The sweep also exposed a
test side effect: a dry-run enum test used a real relative output dir, so a
mutant that ignored `dryRun` wrote `zorphy/lib/enums/` into the checkout;
that test now writes under the temp dir.

## Cycle 22 — #1116: the six remaining monoliths

Continues this decomposition for arrrrny/zorphy#1116: `contract_test_ast_emitter`,
`archetype_composer`, `intent_emitter`, `polymorphic_ir`, `zorphy_mcp_server` and
`entity_creator`, plus the boundary emitter's remaining raw `Code('''…''')`
helper bodies. All six are registered under `module_size_test.dart`.

**RED evidence**:

```
dart test -j 2 test/release/module_size_test.dart
→ 00:00 +0 -1: Some tests failed.
   Actual: ['zorphy/lib/src/emission/boundary_codec_emitter/private_helpers.dart: 403']

dart test -j 2 test/release/intent_identity_runtime_type_test.dart
→ 00:00 +0 -1: Some tests failed.
   the intentName getter must exist
```

**GREEN evidence**:

```
dart test -j 2 test/release/module_size_test.dart → 00:00 +1: All tests passed!
dart test -j 2 test/contract_test test/utils test/runtime/type_ref_emitter_test.dart test/audit/source_emitter_stringbuffer_audit_test.dart → 00:07 +245: All tests passed!
dart test -j 2 test/release/mutation_scope_inventory_test.dart test/release/mutation_weights_inventory_test.dart → 00:00 +14: All tests passed!
dart test -j 2 test/emission/archetype_composer_test.dart → 00:18 +12: All tests passed!
```

## Base repair: entity_tools split back under the module ceiling

**RED evidence** (before the split):

- `cd zorphy && dart test test/release/module_size_test.dart`
  → `00:21 +90 -1: Some tests failed.`
  - `Expected: empty`
  - `Actual: ['zorphy/lib/src/mcp/zorphy_mcp_server/entity_tools.dart: 417']`

**GREEN evidence**:

- `cd zorphy && dart test test/release/module_size_test.dart` → `All tests passed!`
- `cd zorphy && dart test test/mcp/` → `All tests passed!`

The split moves declarations between existing parts of the same library:
`_validateFieldMembers` / `_fieldDefinitions` / `_variantDefinitions` now sit
beside the definition decoders in `definitions.dart`, and `_listEntities` /
`_migrateV3` beside the other tool handlers in `more_tools.dart`.
`entity_tools.dart` 417 → 267, `definitions.dart` 62 → 144, `more_tools.dart`
169 → 237; every module stays under 350. No new source file, so the mutation
scope and the test-pairing baseline are unchanged.

## Cycle 23 — #1250: three modules regrew past the 350-LOC ceiling

The 3.10.2 release gate caught three parts regrown by the #1238/#1239 fixes.
The split moves declarations between EXISTING parts of the same library (the
#1116 cycle's rule): `_readValue` joins the encode/decode expressions in
`wire_stage_encode.dart`, the wire-contract readers join
`resolver_type_helpers.dart`, and the public `emit`/`emitForNode` pipeline
becomes `MockFixtureEmitterPipeline` in `fixture_helpers.dart`. No new source
file, so the mutation scope and the test-pairing baseline are unchanged.
Resulting sizes: `wire_stage.dart` 353 → 242, `wire_stage_encode.dart`
188 → 302, `node_reader_types.dart` 371 → 258, `resolver_type_helpers.dart`
217 → 331, `mock_fixture_emitter.dart` 359 → 278, `fixture_helpers.dart`
210 → 295.

**RED evidence**:

```
cd zorphy && dart test -j 2 test/release/module_size_test.dart
→ 00:00 +0 -1: Some tests failed.
   Actual: [
     'zorphy/lib/src/emission/polymorphic_patch_emitter/wire_stage.dart: 353',
     'zorphy/lib/src/parser/hierarchy_resolver/node_reader_types.dart: 371',
     'zorphy/lib/src/emission/mock_fixture_emitter.dart: 359'
   ]
```

**GREEN evidence**:

```
cd zorphy && dart test -j 2 test/release/module_size_test.dart → 00:00 +1: All tests passed!
cd zorphy && dart test -j 2 test/emission/mock_fixture_emitter_test.dart test/emission/mock_fixture_emitter test/emission/polymorphic_patch_emitter_test.dart test/emission/polymorphic_patch_emitter test/parser/hierarchy_resolver test/parser/hierarchy_resolver_test.dart test/parser/hierarchy_resolver_interfaces_test.dart → 02:07 +99: All tests passed!
cd zorphy && dart test -j 2 test/golden/mock_data_golden_test.dart test/golden/mock_data_compile_test.dart test/golden/polymorphic_patch_golden_test.dart → 00:07 +56: All tests passed!
cd zorphy && dart analyze --fatal-infos lib/src/emission/polymorphic_patch_emitter/ lib/src/parser/hierarchy_resolver/ lib/src/emission/mock_fixture_emitter.dart lib/src/emission/mock_fixture_emitter/ → No issues found!
```

## Base repair: hierarchy_resolver parts back under the module ceiling

The #1257/#1258 fixes grew `resolver_type_helpers.dart` to 503 LOC, so
`test/release/module_size_test.dart` failed and the base branch was red,
which locked the merge task of PR #1263 on this repair (issue #997).

**RED evidence** (before the split):

```
cd zorphy && dart test -j 2
→ +3668 ~1 -1: Some tests failed.
   Failing tests:
     test/release/module_size_test.dart: every module of the nine monoliths is <= 350 LOC
   Actual: ['zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart: 503']
```

**GREEN evidence**:

```
cd zorphy && dart test -j 2 test/release/module_size_test.dart test/parser/hierarchy_resolver test/parser/hierarchy_resolver_test.dart test/parser/hierarchy_resolver_interfaces_test.dart → +74: All tests passed!
cd zorphy && dart analyze --fatal-warnings lib → No issues found!
cd zorphy && dart test -j 2 → 3667 passed, 1 skipped, 2 failures, both load timeouts on a shared host (loadavg ~11 over 4 cores): test/emitters/intent_emitter_test.dart (30 s) and test/cli/v3_cli_and_mcp_e2e_test.dart (3 min)
cd zorphy && dart test -j 1 test/cli/v3_cli_and_mcp_e2e_test.dart → +3: All tests passed! (the timed-out e2e is green when rerun alone; intent_emitter_test.dart is green in the same rerun)
```

The split moves declarations between EXISTING parts of the same library (the
#1250 rule): the wire-contract readers join the wire-type reading in
`node_reader_types.dart`, `_nameLocation`/`_archetypeLabel` join the
diagnostics that call them in `resolve_phases.dart`, and the element
predicates join the graph checks in `resolver_graph_checks.dart`.
`resolver_type_helpers.dart` 503 → 343, `node_reader_types.dart` 257 → 342,
`resolve_phases.dart` 289 → 325, `resolver_graph_checks.dart` 288 → 328;
every module stays under 350. No new source file, so the mutation scope and
the test-pairing baseline are unchanged.

### Review-fix follow-up (#1265 review)

The automated review of the split asked for four corrections, each proved RED
first against the split head:

- `_forwardsRecursionPolicy` checked parameter counts and names but not the
  positional type: an adapter `fromWire(String raw, {...})` was recorded as a
  codec, and the emitted `fromWire(map_<field>, …)` would not compile.
- `_singleWireInterface` keyed candidates by display name, so `a.Foo` and
  `b.Foo` collapsed to one entry and the ambiguity check passed.
- `_declaresWireContract` accepted any type NAMED `ZorphyBoundaryResult`, not
  the one from `zorphy_annotation`.
- `_hasMembers` counted static getters/methods/setters, dropping generic intent
  interfaces that only declare static members.

**RED evidence** (before the fix):

```
cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_types_test.dart test/parser/hierarchy_resolver/resolver_graph_checks_test.dart
→ +8 -4: Some tests failed.
   _hasMembers a generic interface with only STATIC members is a marker: Expected ['StaticOnly<T>'] Actual []
   an interface whose fromWire takes a String is not recorded: Expected empty Actual {'Root': 'Adapter'}
   a foreign type named ZorphyBoundaryResult is not a wire type: Expected empty Actual Set:['Wire']
   two interfaces rendering to the same name are ambiguous: Expected empty Actual {'Root': 'Foo'}
```

**GREEN evidence**:

```
cd zorphy && dart test -j 2 test/release/module_size_test.dart test/parser/hierarchy_resolver test/parser/hierarchy_resolver_test.dart test/parser/hierarchy_resolver_interfaces_test.dart test/parser/declared_interfaces_survivors_test.dart → +87: All tests passed!
cd zorphy && dart analyze --fatal-warnings lib test/parser/hierarchy_resolver → No issues found!
bash scripts/check_test_pairing.sh → OK (4 sources checked, baseline clean and shrank-only)
```

`resolver_graph_checks.dart` gained its mirrored asserting test
(`test/parser/hierarchy_resolver/resolver_graph_checks_test.dart`) for
`_hasMembers` and `_declaringField`, so its grandfathered baseline entry is
removed (the baseline may only shrink). The pairs of `node_reader_types.dart`,
`resolve_phases.dart` and `resolver_type_helpers.dart` are updated in the same
change: the wire-signature cases, the moved `_nameLocation`/`_archetypeLabel`
assertions, and the header that no longer claims the location lookup lives in
`resolver_type_helpers.dart`. Module sizes after the fixes:
`node_reader_types.dart` 350, `resolver_type_helpers.dart` 349,
`resolver_graph_checks.dart` 327, `resolve_phases.dart` 325.


## Cycle 24 — #1344: three >600-LOC sources split into part files (+ the AND combinator fix)

Pure decomposition: `shared_part_builder.dart` (56 → 34 + `shared_part_builder_emission.dart` 22), `archetype_parser.dart` (114 → 72 + `archetype_parser_resolution.dart` 42) and `zorphy_contract_extractor.dart` (155 → 115 + `zorphy_contract_extractor_helpers.dart` 40) move their inline helpers into sibling `part` files behind thin public delegates, so the public surface is byte-identical. The PR adds each part's mirrored asserting test, splits the three mutation weights (totals preserved) and raises `mutationUngradedBudget` 105 → 108 for the three newly scoped parts.

One behavioral fix ships in the same PR: the moved `_combinatorsExpose` combined multiple `show` clauses with OR instead of AND, so a later `show` that omitted a name still exposed it (e.g. `show A, B show B` still exposed `A`). It now ANDs the clauses, and the new two-show test pins it.

**RED evidence** (commands run):

```
# pre-fix: _combinatorsExpose combined show clauses with OR
$ cd zorphy && dart test --reporter expanded -j 2 test/shared_part_builder_emission_test.dart --name "show clause narrows"
  → 00:12 +0 -1: visibleNodeNames: a later show clause narrows the namespace [E]
     Expected: not contains 'Alpha'
       Actual: Set:['Holder', 'Alpha', 'Beta']
     ...Some tests failed.

# post-fix: the AND combination
$ cd zorphy && dart test -j 2 test/shared_part_builder_emission_test.dart
  → 00:18 +5: All tests passed!
```

The decomposition itself is equivalent-mutant (no public behavior changes); its sweep is deferred to the merge gate, and this PR also edits `mutation_scope_inventory_test.dart` (budget/comment), so the artifact gate's unchanged-test lock is not held and the shape-1 record above is the RED evidence `scripts/tdd_artifact_gate.sh` requires. Sliced verification (the files this PR touches; the full suite is the merge gate's job): `dart test -j 2` on the emission, archetype-parser, contract-extractor-helpers and mutation-scope-inventory files — all green; `dart analyze` clean on every changed file; `dart format --set-exit-if-changed` clean.


## Cycle 25 — #1346: archetype_parser data model extracted to a colocated part (review fixes for #1355)

Behavior-preserving extraction (issue #1346, epic #1344): `zorphy/lib/src/parser/archetype_parser.dart` (454 → 243 LOC) had its static data model — `ZorphyMemberBody`, `ZorphyArchetype`, the six checker constants, `ArchetypeDeclaration`, `ArchetypeLibraryIr` — moved verbatim into a new colocated `part` `zorphy/lib/src/parser/archetype_parser/model.dart` (213 LOC); the root keeps the doc/imports/`part` directives and the whole `ArchetypeParser` class. Zero public API / export / import-path changes. The PR adds the mirrored test `zorphy/test/parser/archetype_parser/model_test.dart`. This fixes round also withdraws the `zorphy/mutation-swept.txt` row for `model.dart` (a row is withdrawn, never kept, when a sweep finds a survivor — AGENTS.md rule 7).

**RED evidence (behaviour-preserving)** (commands run):

The extraction is equivalent-mutant (no runtime behavior change — confirmed by the PR and by the zuerrra-review bot, which reports 0 actionable findings). The mutation sweep of the root file is the executable falsification: the monolithic root on base carried the model block that the existing tests did not fully kill; after the extraction the root holds only the `ArchetypeParser` class and the moved model is pinned by the new mirrored test in the part. The line-207 `_readExplicitSubTypes` guard's `list.isNull` mutant is pinned by a focused regression added here (`test/parser/archetype_parser/explicit_sub_types_test.dart`, which reads a present `explicitSubTypes` list and fails on the flipped guard), and the `delegates to ArchetypeResolution` group is green on the base-updated branch after the base-green fix corrected its assertion to the real `$Target` ClassElement name.

```
# base bc9b10f (pre-extraction root, model block present), parser-test detector
#   (the delegates group was red there pre-assertion-fix, so excluded)
$ cd zorphy && dart run zuraffa_mutation_test --allow-local-full -f all -o /tmp/mut-f-base /tmp/cfg-root-base.xml
  Planned 83 mutations!
  Undetected Mutations: 15 (18.07%)

# HEAD 3353aacc (base-updated branch; extracted root, model in the model.dart part),
#   broadened detector: archetype_parser_test + model_test + explicit_sub_types_test;
#   delegates green on the base-updated branch
$ cd zorphy && dart run zuraffa_mutation_test --allow-local-full -f all -o /tmp/mut-f-head /tmp/cfg-root-full2.xml
  Planned 57 mutations!
  Undetected Mutations: 0 (0.00%)
```

Detector: `dart test -j 2 test/parser/archetype_parser_test.dart test/parser/archetype_parser/model_test.dart test/parser/archetype_parser/explicit_sub_types_test.dart` — the full parser suite, the new mirrored model test, and the new focused line-207 regression. The base run predates the base-green assertion fix and the new test, so its detector excluded the then-red delegates group; the HEAD run includes it (green) plus the new regression, reaching 0 undetected. The part's own residual (model.dart 4 equivalent mutants per the PR's ladder run) is why the `mutation-swept.txt` row is withdrawn and the part's sweep is deferred to the merge gate, per the #1350 Cycle 24 precedent.

Sliced verification (the files this PR touches; the full suite is the merge gate's job): `dart test -j 2 test/parser/archetype_parser/model_test.dart test/parser/archetype_parser_resolution_test.dart` green; `dart analyze` clean on the PR's lib files; `dart format --set-exit-if-changed` clean. Full suite deferred to the merge gate.
## Cycle 25 — #1347: split zorphy_contract_extractor.dart into cohesive <=600-LOC part files

Pure decomposition, no behavior change: the 556-LOC `zorphy_contract_extractor.dart` becomes a 134-LOC facade (public entry points `extractFromLibrary`/`extractFromClass` + the private const/field, verbatim) and its eight private methods move verbatim into two sibling `part` files under `zorphy/lib/src/contract_test/zorphy_contract_extractor/` as library-private extensions on the class — `field_extraction.dart` (313 LOC: `_fields`, `_fieldSpec`, `_typeOverrideFor`, `_pointerPaths`) and `variant_extraction.dart` (135 LOC: `_unionMembers`, `_unionVariants`, `_variant`, `_nestedVariant`). The public import path and every public signature are unchanged (all are `part`s of one library). The PR registers the two new parts in `mutation-scope.xml`, raises `mutationUngradedBudget` 108 → 110, adds a paired test per new part (driving the public entry) plus a structural decomposition guard, and splits the mutation weights.

**RED evidence** (commands run):

```
# pre-split: the part files do not exist and the facade still defines the moved methods
$ cd zorphy && dart test -j 1 test/contract_test/zorphy_contract_extractor/split_test.dart
  → 00:00 +0 -4: Some tests failed.
     split: the two cohesive part files exist under the subdirectory
       Expected: true   Actual: false
       field_extraction.dart part missing — the split is not applied
     ... (the facade-defines-a-moved-method and LOC assertions fail the same way)

# post-split: the same guard against the split tree
$ cd zorphy && dart test -j 1 test/contract_test/zorphy_contract_extractor/split_test.dart
  → 00:00 +4: All tests passed!
```

The decomposition itself is equivalent-mutant (no public behavior changes); its sweep is deferred to the merge gate, and this PR also edits `mutation_scope_inventory_test.dart` (budget/comment), so the artifact gate's unchanged-test lock is not held and the shape-1 record above is the RED evidence `scripts/tdd_artifact_gate.sh` requires. Sliced verification (the files this PR touches; the full suite runs once before the final push): `dart test -j 2` on the extractor, helpers, both paired parts and the split guard — all green (43 tests); `dart analyze` clean on every changed file; `dart format --set-exit-if-changed` clean; `mutation_scope_inventory_test.dart` green (+12) with the two new parts scoped and the budget raised.
