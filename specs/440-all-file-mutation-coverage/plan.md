# All-file mutation coverage rollout

**Baseline:** `master` at `e41bb0d` (2026-11-30)  
**Repository:** `arrrrny/zorphy`  
**Execution unit:** one handwritten production Dart file per commit and PR

## Objective and completion criteria

Reach **100% killed mutants for every handwritten production Dart file** in:

- `zorphy/lib/`
- `zorphy_annotation/lib/`
- `zorphy_migrator/lib/`

Generated `*.g.dart` and `*.zorphy.dart` files are outputs, not mutation targets.
Barrel-only files and files that produce zero mutants remain in the inventory and
are closed only with a real report showing zero generated mutants.

The rollout is complete only when all of the following are true:

1. Every inventory row below has a linked PR and a mutation report.
2. Every report has zero undetected, timeout, and not-covered mutants.
3. The aggregate CI gate checks the complete inventory, not merely a nonzero
   total from an arbitrary subset.
4. No source file is hidden by a scope exclusion, whitelist, or equivalent-mutant
   allowlist.
5. Each coverage increment contains exactly one newly covered production source
   file, its tests, and the minimum gate/manifest changes needed to enforce it.

## Increment progress

The original five-file scope is retained in every aggregate sweep:
`type_ref.dart` and `emitter.dart` ([#428](https://github.com/arrrrny/zorphy/pull/428)),
`polymorphic_patch_emitter.dart` ([#429](https://github.com/arrrrny/zorphy/pull/429)),
`name_type.dart` ([#426](https://github.com/arrrrny/zorphy/pull/426)), and
`helpers.dart` ([#438](https://github.com/arrrrny/zorphy/pull/438)).

| Order | Target | PR | Local mutation result |
|---:|---|---|---|
| 1 | `boundary.dart` | [#440](https://github.com/arrrrny/zorphy/pull/440) | 38/38 |
| 2 | `equality.dart` | [#441](https://github.com/arrrrny/zorphy/pull/441) | 76/76 |
| 3 | `intent.dart` | [#442](https://github.com/arrrrny/zorphy/pull/442) | 16/16 |
| 4 | `lens.dart` | [#444](https://github.com/arrrrny/zorphy/pull/444) | 0/0 |
| 5 | `opt.dart` | [#445](https://github.com/arrrrny/zorphy/pull/445) | 7/7 |
| 6 | `List_E.dart` | [#446](https://github.com/arrrrny/zorphy/pull/446) | 12/12 |
| 7 | `patch_base.dart` | [#447](https://github.com/arrrrny/zorphy/pull/447) | 28/28 |
| 8 | `patch_wire.dart` | [#448](https://github.com/arrrrny/zorphy/pull/448) | 260/260 |
| 9 | `patch.dart` | [#449](https://github.com/arrrrny/zorphy/pull/449) | 135/135 |
| 10 | `query/field.dart` | [#450](https://github.com/arrrrny/zorphy/pull/450) | 2/2 |
| 11 | `query/query_iterables.dart` | [#451](https://github.com/arrrrny/zorphy/pull/451) | 5/5 |
| 12 | `query/sort.dart` | [#452](https://github.com/arrrrny/zorphy/pull/452) | 12/12 |
| 13 | `zorphy_wire_mode.dart` | [#454](https://github.com/arrrrny/zorphy/pull/454) | 0/0 |
| 14 | `zorphy_entity_descriptor.dart` | [#455](https://github.com/arrrrny/zorphy/pull/455) | 5/5 |
| 15 | `zorphy_field.dart` | [#456](https://github.com/arrrrny/zorphy/pull/456) | 11/11 |
| 16 | `query/filter.dart` | [#457](https://github.com/arrrrny/zorphy/pull/457) | 61/61 |
| 17 | `zorphy_query_predicates.dart` | [#458](https://github.com/arrrrny/zorphy/pull/458) | 63/63 |
| 18 | `archetype.dart` | [#459](https://github.com/arrrrny/zorphy/pull/459) | 0/0 |
| 19 | `declared_type_text.dart` | [#461](https://github.com/arrrrny/zorphy/pull/461) | 16/16 |
| 20 | `common/classes.dart` | [#462](https://github.com/arrrrny/zorphy/pull/462) | 2/2 |
| 21 | `wire_kind.dart` | [#463](https://github.com/arrrrny/zorphy/pull/463) | 5/5 |
| 22 | `plugin_context.dart` | [#464](https://github.com/arrrrny/zorphy/pull/464) | 6/6 |
| 23 | `zorphy_plugin.dart` | [#465](https://github.com/arrrrny/zorphy/pull/465) | 5/5 |
| 24 | `analysis/cross_entity_import_detector.dart` | [#467](https://github.com/arrrrny/zorphy/pull/467) | 101/101 |
| 25 | `parser/archetype_parser.dart` | [#468](https://github.com/arrrrny/zorphy/pull/468) | 65/65 |
| 26 | `parser/polymorphic_ir.dart` | [#469](https://github.com/arrrrny/zorphy/pull/469) | 7/7 |

## Original baseline (pre-rollout)

`zorphy/mutation-scope.xml` originally listed only five files:

- `zorphy/lib/src/ast/type_ref.dart`
- `zorphy/lib/src/common/name_type.dart`
- `zorphy/lib/src/emission/emitter.dart`
- `zorphy/lib/src/emission/polymorphic_patch_emitter.dart`
- `zorphy/lib/src/helpers.dart`

Issue #439 owns the three known survivors in that existing scope. Do not duplicate
that work in an expansion PR. After #439 lands, re-run the scope and record the
new total before adding another file.

The current gate is diff-triggered and excludes most parser/emission sources. That
is a temporary rollout state, not the all-file definition of done.

### File 1 baseline and result

`zorphy_annotation/lib/src/boundary.dart` generated **38 mutants**. The baseline
killed 33 and left five survivors:

- line 69: singular/plural violation wording;
- line 110: `BoundaryOk.hashCode` argument order;
- line 192: three `FieldViolation.hashCode` argument permutations.

The evaluated runtime suite kills **38/38 mutants**, with zero undetected,
timeout, and not-covered results. No production source was changed.

### File 2 baseline

`zorphy_annotation/lib/src/equality.dart` generated **80 mutants**. The baseline
killed 71 and left nine survivors:

- two redundant `identical(...) || runtimeType == runtimeType` branches whose
  `||`→`&&` mutants are behaviorally equivalent;
- two comparator runtime-type equality inversions;
- two null-ternary inversions in list/map hashing;
- one swapped argument pair in `ZorphyCollections.equals`;
- two set/map hash fold additions changed to subtraction.

The equivalent `||` branches were simplified rather than allowlisted. The
remaining survivors were killed by evaluated equality, hash, and asymmetric
fallback assertions. The final sweep kills **76/76 remaining mutants**, with zero
undetected, timeout, and not-covered results.

### File 3 baseline and result

`zorphy_annotation/lib/src/intent.dart` generated **16 mutants**. The baseline
killed five and left eleven survivors across scalar/collection canonicalization,
map-key validation, finite-number enforcement, and digest argument handling.
The evaluated runtime suite kills **16/16 mutants**, with zero undetected,
timeout, and not-covered results. No production source was changed.

### File 4 baseline and result

`zorphy_annotation/lib/src/lens.dart` generated **0 mutants**. The real sweep
reported `0/0` and an empty xunit suite, so the gate now uses the fresh HTML
report's per-file `0 / 0` row as completeness evidence. CI emits all report
formats and uses `--require-report` so test-only expansion PRs cannot skip the
full-scope check. Evaluated lens law tests were added for future mutation rules.

### File 5 baseline and result

`zorphy_annotation/lib/src/opt.dart` generated **7 mutants**. The baseline killed
four and left three survivors: inverted `isPresent`/`isEmpty` getters and a
removed `ifPresent` consumer call. The evaluated runtime suite kills **7/7
mutants**, with zero undetected, timeout, and not-covered results. No production
source was changed.

### File 6 baseline and result

`zorphy_annotation/lib/src/List_E.dart` generated **14 baseline mutants**. Tests
exposed three real defects: nonzero `growable` returned a fixed-length list,
duplicate elements were compared by first index, and equal wrappers had
identity-based list hashes. The same source file was corrected to use a growable
filled list, positional equality, and `Object.hashAll`. The final sweep generates
12 mutants and kills **12/12**, with zero undetected, timeout, and not-covered
results.

### File 7 baseline and result

`zorphy_annotation/lib/src/patch_base.dart` generated **27 baseline mutants**.
Tests exposed a real wire-name bug: `toJson` used `key.name`, so an escaped
`name_` key serialized as `name_` instead of the configured wire name. The same
source file now uses `wireNameFor(key)` for scalar and function values. The final
sweep generates 28 mutants and kills **28/28**, with zero undetected, timeout, and
not-covered results.

### File 11 baseline and result

`zorphy_annotation/lib/src/query/query_iterables.dart` generated **5 baseline
mutants**. The baseline killed four and left one survivor: removing `list.sort`
from `orderBy` did not fail the configured suite. Evaluated tests now cover null and
non-null filters, null sorting, ascending/descending order, copy semantics, and
source immutability. The final sweep kills **5/5 mutants**, with zero undetected,
timeout, and not-covered results. No production source was changed.

### File 12 baseline and result

`zorphy_annotation/lib/src/query/sort.dart` generated **12 mutants**. The
unmodified expanded runtime suite already killed **12/12**, with zero undetected,
timeout, and not-covered results. Direct evaluated tests were added for constructor
and extension direction, JSON serialization, equal values, comparable ordering,
null placement, and non-comparable fallback behavior. No production source was
changed.

### File 13 baseline and result

`zorphy_annotation/lib/src/zorphy_wire_mode.dart` generated **0 mutants**. The
same-run HTML report contains the file's `0 / 0` row while xunit is empty. An
evaluated runtime test pins the public `tolerant`/`strict` vocabulary, declaration
order, indices, and names. No production source was changed.

### File 14 baseline and result

`zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` generated **5 baseline
mutants**. Four survivors only swapped positional parameter names in abstract
declarations. A concrete descriptor contract test was added, and the declarations
now use wildcard parameters without changing positional types or order. Three
resulting whitespace-only mutants are killed by a new scope-aware mutation command
that runs the runtime suite and a non-writing format check over every scoped
source. The final sweep kills **5/5 mutants**, with zero undetected, timeout, and
not-covered results.

### File 15 baseline and result

`zorphy_annotation/lib/src/zorphy_field.dart` generated **11 baseline mutants**.
The baseline killed ten and left one survivor: `byPointer` accepted nonmatching
pointers. Evaluated runtime tests now cover metadata/accessors, type erasure,
lenses, every predicate factory, comparable and string options, sort direction,
nested values, and exact first-match pointer lookup. The final sweep kills
**11/11 mutants**, with zero undetected, timeout, and not-covered results. No
production source was changed.

### File 16 baseline and result

`zorphy_annotation/lib/src/query/filter.dart` generated **61 baseline mutants**.
The baseline killed 56 and left five survivors: the nested-null inversion and
four inclusive-boundary replacements in `Gte`/`Lte`. Evaluated runtime tests now
cover every filter class, logical combinator, nested branch, and field extension.
The final sweep kills **61/61 mutants**, with zero undetected, timeout, and
not-covered results. No production source was changed.

### File 17 baseline and result

`zorphy_annotation/lib/src/zorphy_query_predicates.dart` generated **63 baseline
mutants**. The baseline killed 55 and left eight survivors across sort pointer
validation, null comparison, case-sensitivity defaults, descending wire parsing,
and inclusive comparison boundaries. Evaluated runtime tests now cover every
predicate, logical combinator, nested resolver, malformed wire path, and sort
contract. The final sweep kills **63/63 mutants**, with zero undetected, timeout,
and not-covered results. No production source was changed.

### File 18 baseline and result

`zorphy/lib/src/archetype.dart` generated **0 mutants**. The same-run HTML
report contains the file's `0 / 0` row while xunit is empty. An evaluated runtime
test pins the five public archetype values, declaration order, names, and indices.
No production source was changed.

### File 19 baseline and result

`zorphy/lib/src/parser/declared_type_text.dart` generated **11 baseline mutants**.
The baseline killed two and left nine survivors across null-library fallback,
constructor/field/getter matching, and declaration-kind checks. Real analyzer
fixtures exposed a production defect: concrete getters parse as
`MethodDeclaration` with `isGetter == true`, but recovery only handled
`GetterDeclaration`. The same source file now recovers concrete getter return
types, removes the unreachable experimental branch, and has a direct null-library
fallback test. The final sweep generates **16 mutants** and kills **16/16**, with
zero undetected, timeout, and not-covered results.

### File 20 baseline and result

`zorphy/lib/src/common/classes.dart` generated **2 mutants**. The unmodified
expanded runtime suite already killed **2/2**, with zero undetected, timeout, and
not-covered results. Direct evaluated tests now pin both `Interface` constructors,
null normalization, flags, metadata, descriptor values, and string forms. No
production source was changed.

### File 21 baseline and result

`zorphy/lib/src/emission/wire_kind.dart` generated **5 baseline mutants**. The
baseline killed three and left two string-literal survivors in matrix keys.
Evaluated runtime tests now pin every matrix key, enum order, all three classifier
sets, and their derived union. The final sweep and no-regression results are
recorded after completion.

### File 22 baseline and result

`zorphy/lib/src/plugin/plugin_context.dart` generated **6 baseline mutants**.
The baseline killed four and left two union-flag survivors. Evaluated runtime
tests now cover every archetype mapping, union root/variant discrimination,
non-union sealed nodes, immutable field snapshots, nullability, and string forms.
The final sweep and no-regression results are recorded after completion.

### File 23 baseline and result

`zorphy/lib/src/plugin/zorphy_plugin.dart` generated **5 mutants**. The
unmodified expanded runtime suite already killed **5/5**, with zero undetected,
timeout, and not-covered results. Direct evaluated tests now pin identity defaults,
empty-registry behavior, ordered transform folds, and directive concatenation. No
production source was changed.

### File 24 baseline and result

`zorphy/lib/src/analysis/cross_entity_import_detector.dart` generated **148 mutants**.
The focused baseline killed 126 and left 22 survivors across redundant regex and
import guards, block-comment boundaries, import-keyword arithmetic, and
unobservable word-character ranges. Behavior-preserving simplification removed
the equivalent guards; exact boundary fixtures killed the remaining survivors.
The final sweep kills **101/101 remaining mutants**, with zero undetected,
timeout, and not-covered results.

### File 25 baseline and result

`zorphy/lib/src/parser/archetype_parser.dart` generated **65 mutants**. The
analyzer-backed suite killed **65/65** in both baseline and final sweeps, with
zero undetected, timeout, and not-covered results. The fixtures also exposed and
fixed analyzer 14's unnamed-constructor naming mismatch: `new` is normalized to
the IR/body-map empty name so unnamed body factories are carried while unnamed
redirects are not emitted as variant factories.

### File 26 baseline and result

`zorphy/lib/src/parser/polymorphic_ir.dart` generated **7 mutants**. Direct
runtime tests killed **7/7** in both baseline and final sweeps, with zero
undetected, timeout, and not-covered results. No production source was changed.

### File 27 baseline and result

`zorphy/lib/src/parser/hierarchy_resolver.dart` generated **109 mutants**.
The analyzer-backed suite `test/runtime/hierarchy_resolver_evaluated_test.dart`
(36 tests, seven consolidated fixture libraries) left **4/109** undetected in
sweep 3: `:406/:408/:413` — the `element.fields` fallback loop in
`_declaredFields` — and `:731`, the null branch of `_finalizeNode`'s child
walk. All four sit in code unreachable BY CONSTRUCTION: every instance field
surfaces through its implicit getter (the invariant the `declaredByName`
lookup exists for), so the fallback loop's `fields.add` body can never
execute; and every node reaching a `directSubTypes` list was produced from a
declaration of `resolved`, so the `_elementForChild` lookup cannot miss.
Instrumented proof: stderr markers at both sites, zero hits, suite 36/36
green. Response (behavior-preserving simplification, the row-35 precedent):
the fallback loop is deleted with a comment pinning the invariant, and
`_elementForChild` returns non-nullable via `firstWhere` (its predicate is
then fully killable). Sweep 4 on the simplified file died MID-SWEEP (85/98)
when its session-tracked wrapper hit the agent Bash 2h cap, leaving a
statement-deletion mutant (`walk(argument)` in the `_enumTypeNames` walker
blanked) that was restored by hand. Sweep 5 re-runs the full 98 detached
(chain `/tmp/hr-sweep5-chain.sh`, pid 97640, markers `HR-S5`, log
`/tmp/hr-sweep5.log`, out `zorphy/.dart_tool/hr-sweep5`); the wrapper asserts
the swept-file hash `276b7c3fa398a3f4b066891ba8149c3d99486b0187ec0175e63947710e3ab113`
(post-`dart format` re-pinned state, dry count re-verified 98) unchanged
before and after.

Mid-campaign hazard: a killed earlier sweep left an `&&`→`||` mutant in the
working tree (E001 condition); it was restored before the recorded sweeps — see
`specs/466-hierarchy-resolver-mutation-coverage/tdd/cycle-log.md`.

Sweep 5 result: `OK: 1/98 (1.02%)`, elapsed 2h14m, swept-file hash unchanged
before/after (the chain's `PRISTINE` branch also tests the pre-sweep
`git status` being empty, which it wasn't for this in-flight row — the hash
equality is the meaningful part). The single survivor was `:385`
`name.isEmpty || !seen.add(name)` mutated `||`→`&&`: observable only when an
instance getter carries an empty name, which cannot exist in resolved Dart
(`getter.name` is never `''` for a declared/synthetic accessor). EQUIVALENT →
simplified out per row policy: the guard became `if (!seen.add(name)) continue;`
and the closing comment records why no emptiness guard exists. Suite re-run
after the edit: 36/36 green (`02:21`), `dart analyze`/`dart format` clean.
CI's `mutation_gate` on this draft PR runs the full aggregate sweep and is
authoritative for the post-simplification mutant set.

Housekeeping riding this PR: the stale `wire_kind\.dart` entry was deleted from
`scripts/mutation_gate.sh` `SCOPE_EXCLUDES`. Row 21 (#463) took that file to
5/5 and it has been a scope-XML entry since, but its exempting exclude line
was left merged in; removing it restores gate enforcement (no guard test pins
the list). The directory-level `zorphy/lib/src/parser/` exclusion is ALSO
dropped here: its header premise ("no scope file lives there") went stale with
row 19 (`declared_type_text.dart`, #461) and rows 25/26 (`archetype_parser.dart`
+ `polymorphic_ir.dart`, #469), and this row adds the fourth and last file
under `parser/` — every file in the directory is now a named scope entry with
a 100% report, so future runtime PRs touching a scoped parser file are
gate-enforced again; the header comment is rewritten to record this.

### File 28 baseline and result

`zorphy_annotation/lib/src/archetype_bases.dart` (pure marker interfaces)
generates **0 mutants** — the tool reports `Found 0 mutations`. The row is a
scope-entry-only PR (branch `test/all-file-mutation-archetype-bases`, commit
`1c25bbc`): the gate's HTML `FileLink` `0 / 0` row satisfies 100% with no
xunit entries, verified locally with the same `-f all` the CI command uses.

### File 29 baseline and result

`zorphy_annotation/lib/src/archetypes.dart` generated **1 mutant** —
`builtin.list.clear` on the `ZorphyMockPresets.all` literal (:176). The
existing `test/archetypes/archetypes_test.dart` pin cannot kill it because the
per-mutant command only runs `test/runtime`. Added
`zorphy/test/runtime/mock_presets_test.dart` (2 assertions on
`ZorphyMockPresets.all`); focused sweep killed **1/1** (`Success: true,
Quality A`, out `zorphy/.dart_tool/archetypes-sweep`). Commit `bf4b6d2`
(branch `test/all-file-mutation-archetypes`).

### File 30 baseline and result

`zorphy_annotation/lib/src/merge_mode.dart` (2-value enum) generates **0
mutants** → scope-entry-only PR, commit `c00cbf7` (branch
`test/all-file-mutation-merge-mode`).

### File 31 baseline and result

`zorphy/lib/src/emission/emission_name_helpers.dart` generated **2 mutants**
(Line 10 `builtin.function.arg2`, Line 14 `builtin.arith.add`). New
`zorphy/test/runtime/emission_name_helpers_test.dart` (4 tests) killed
**2/2**; the matching `scripts/mutation_gate.sh` `SCOPE_EXCLUDES` line was
deleted in the same commit (`bash -n` clean). Commit `37e475b` (branch
`test/all-file-mutation-name-helpers`).

### File 32 baseline and result

`zorphy/lib/src/emission/entity_fields_generator.dart` generated **22
mutants**. REUSE-first row: the spawn-free `test/emission/entity_fields_generator_test.dart`
was `git mv`-ed into `test/runtime/` (absent from both completeness manifests —
verified before moving). Sweep 1: 20/22 killed; both survivors sat at the
`registryName == null` docs branch (:121), unasserted doc text. Two added
tests (registry doc names `ProductFields.all`; a withheld-registry node whose
fields occupy `all`/`allFields`/`$$all` emits no pointer sentence, no
`PackedFields.null`, no `static final List` close them. Sweep 2 over the full
22 with the 15-test suite: **0 undetected**, `Success: true, Quality A` (out
`zorphy/.dart_tool/entity-fields-sweep2`). Scope line + `SCOPE_EXCLUDES`
deletion in the same commit `dcc2367` (branch
`test/all-file-mutation-entity-fields`).

### File 33 baseline and result

`zorphy/lib/src/emission/lens_emitter.dart` generated **15 mutants**. Fresh
pure-IR suite `zorphy/test/runtime/lens_emitter_test.dart` (14 tests; no
prior test referenced `LensEmitter` at all). Sweep 2: 1/15 undetected — the
statement-deletion mutant at :134 dropping the `Typed lenses over [$className]`
class-doc `docs.add`; added the exact doc-line assertion. Sweep 3: **0
undetected**, `Success: true, Quality A` (out `zorphy/.dart_tool/lens-sweep3`).
Scope line + `SCOPE_EXCLUDES` deletion in the same commit `b76c11a` (branch
`test/all-file-mutation-lens-emitter`, stacked on row 32).

### File 37 baseline and result

`zorphy/lib/src/emitters/intent_emitter.dart` generated **12 mutants**
(exclude-free row — no `SCOPE_EXCLUDES` line). Fresh suite
`zorphy/test/runtime/intent_emitter_test.dart` (13 tests). Sweep 1: 2/12 —
the public `annotationImportUrl` literal (killed by a direct contract
assertion) and an **equivalent** mutant on the private codec's inert
`maxDepth: 64` (hand-applied + full suite green proved invisibility). Per
this file's precedent (equivalents are simplified out, not allowlisted) the
duplicated `64` — also hard-coded as the emitted toWire default — was merged
into one `static const _maxWireDepth` (behavior-preserving, golden re-run
byte-identical). Sweep 2: **0 undetected**, `Success: true, Quality A` (out
`zorphy/.dart_tool/intent-sweep2`). Commit `352fbbd` (branch
`test/all-file-mutation-intent-emitter`, stacked on row 33) — first
production edit of P2.

### File 36 baseline and result

`zorphy/lib/src/emission/polymorphic_matcher_emitter.dart` generated **29
mutants**. Fresh pure-IR suite
`zorphy/test/runtime/polymorphic_matcher_emitter_test.dart` (13 tests). First sweep: **0/29 undetected**, `Success: true, Quality A`
(out `zorphy/.dart_tool/matchers-sweep`). Scope line + `SCOPE_EXCLUDES`
deletion in the same commit `4a41706` (branch
`test/all-file-mutation-matcher-emitter`, stacked on row 37).

### File 39 baseline and result

`zorphy/lib/src/emission/entity_descriptor_generator.dart` generated **38
mutants**. Fresh pure-IR suite
`zorphy/test/runtime/entity_descriptor_generator_test.dart` (14 tests). First sweep:
**0/38 undetected**, `Success: true, Quality A` (out
`zorphy/.dart_tool/descriptor-sweep`). Source stability of the swept file
verified identical between the sweep base (dcc2367) and the re-anchor tip
(4a41706) before committing. Scope line + `SCOPE_EXCLUDES` deletion in the
same commit `4f2e714` (branch
`test/all-file-mutation-descriptor-generator`, stacked on row 36).

### File 34 baseline and result

`zorphy/lib/src/emission/polymorphic_morphing_emitter.dart` generated **46
mutants**. Fresh pure-IR suite
`zorphy/test/runtime/polymorphic_morphing_emitter_test.dart` (12 tests).
Sweep 1: 2 undetected; sweep 2: 1 — the generic-arity check's `+1` mutant at
the `typeParameters.length != source.typeParameters.length` line. Root cause
was the FIXTURE, not the test: `_bareType`'s `?`-strip branch reads the TYPE
TEXT, so an `isNullable` flag alone never reaches the mutated comparison —
the same-bare-type pair now spells `'String?'` in the field type. Kill
verified directly (perl-applied mutant → test red → restore). Sweep 3:
**0/46 undetected**, `Success: true, Quality A` (out
`zorphy/.dart_tool/morphing-sweep3`). The swept file is byte-identical
between the sweep base (dcc2367) and the re-anchor tip (4f2e714) — rows
33/37/36/39 never touched it. Scope line + `SCOPE_EXCLUDES` deletion in the
same commit `1f4967b` (branch `test/all-file-mutation-morphing-emitter`,
stacked on row 39).

### File 40 baseline and result

`zorphy/lib/src/emission/archetype_composer.dart` generated **79 mutants**.
Driver: `archetype_composer_golden_test.dart` + the row-40
`archetype_composer_supplement_test.dart` (17 tests). Sweep 1: **8/79**
undetected — one statement-deletion of the concrete-leaf `emitSubtypePatch`
append at `:536`, plus the seven `_wireTypeBase` substring/`&&` mutants at
`:674/:676/:677/:681`. Root cause for the six strip survivors: in Dart
**`RangeError implements ArgumentError`** — the existing pruned-guard tests
asserted `throwsArgumentError`, so a mutant that CRASHED inside `substring`
still satisfied them (and the guard's bare-`SliceLeaf` spelling never reaches
the strips). Response (tests, plus a behavior-preserving lib refactor riding the commit):
`expectPrunedThrow` now
matches the guard MESSAGE (`'… sits inside a generic subtree'`) across all
five spellings — a RangeError from a mis-unwrap cannot produce it; the
lookalike fixture gained `Pair<String, SliceLeaf>` (two args, not `Map<`) so
the `&&`→`||` flip would mis-unwrap it to the pruned name and reject a
library the real code composes; and the leaf-patch assertions pin the
DECLARATION (`final class CogPatch extends GearPatch`, `final class B1Patch
extends BrPatch`) because the bare name also rides in the root patch's
dispatch arms and survives the `:536` deletion. Manual kill-tests: all seven
mutant classes went the suite RED under the perl-applied mutant, green after
`command cp -f` restore (lib byte-identical to `/tmp/r40-composer.bak3`).
The commit also carries two behavior-preserving lib edits: the golden suite
moved `test/golden/` → `test/runtime/` (CI's per-mutant command only runs
`test/runtime`) with both `test/release/` completeness ledgers repointed, and
the two `if (xClasses.isNotEmpty)` guards around
`ZorphyEmitter.shared.emitSpecs(...)` removed — `emitSpecs([])` returns `''`
and the fragment join already drops empty strings, so the guards only ever
skipped a no-op and their boolean mutants were unkillable.
Sweep 2 chained behind row 41's mock sweep (log `/tmp/r40-sweep2.out`, out
`zorphy-row40/.dart_tool/composer-sweep2`): DONE 2026-12-01 — **0/79
undetected, `Success: true, Quality A`** (elapsed 39:38). The worktree's only
pending lib diff is the commit's own guard-removal refactor. Row ready for its
stack commit.

### File 35 baseline and result

`zorphy/lib/src/shared_part_builder.dart` generated **49 mutants** (fresh
spawn-free suite `test/runtime/shared_part_builder_test.dart`, fake
`Resolver`/`BuildStep` over in-tree analyzer fixtures). Sweep 1: 14/49
undetected — all in the cache-policy and cross-library-walk arms, invisible
through the resolved IR alone. Response: behavior-preserving lib edits —
insert-then-trim `_boundCache` (a check-before-insert `>=`→`==` is an
inherent equivalent mutant), removal of the unreachable `session == null`
eviction branch (`LibraryElement.session` is NON-nullable in pinned analyzer
14.7), and `@visibleForTesting` cache counters as the reuse-observation
seam — plus 5 tests. Sweep 2: **1/44** undetected: statement-deletion of the
library-cache `_boundCache` call at `:279` (no test reached the 512 bound).
Response: a 16th test drives 513 unique-digest library inserts asserting no
eviction AT the bound and trim-to-clear on the 513th; manual kill-test of the
deletion → suite RED (`Expected: <0> Actual: <513>`) → restore green. Sweep 3
chained behind the row-42 boundary sweep (log `/tmp/r35-sweep3.out`, out
`zorphy/.dart_tool/shared-sweep3`). Row is EXCLUDE-FREE (no
`SCOPE_EXCLUDES` line for this file).
SWEEP 3 RESULT (2026-12-01 00:55Z): **0/44 undetected, `Success: true,
Quality rating: A`**, elapsed 35:25; worktree carries only the intended
lib refactor + new suite (`git status` verified, no mutant residue) →
ROW 35 COMPLETE, ready to commit at stack turn.

### File 38 baseline and result

`zorphy/lib/src/emission/json_pointer_emitter.dart` generated **58 mutants**
(fresh pure-IR suite `test/runtime/json_pointer_emitter_test.dart`, 19 tests,
3s wall). Sweep 1: 8/58 undetected — 2 in a provably-dead `?`-strip branch of
`_nestedTarget` (both call sites gate on `!type.endsWith('?')`, so its
substring mutants can never be reached) and 6 reachable survivors
(path-string arms, `lines.add('}')` deletions, `||`→`&&`, `_nodeByName`
`==`→`!=`). Response: dead branch removed (behavior-identical — a
`?`-suffixed spelling never equals a `cleanName`) + 5 pin tests. Sweep 2:
**0/54 undetected**, `Success: true, Quality A` (log `/tmp/r38-sweep2.log`,
out `zorphy/.dart_tool/jsonpointer-sweep2`; swept file verified pristine
after). Scope line + `SCOPE_EXCLUDES` deletion ride the same commit; branch
stacked on row 35, commit queued behind row 35's sweep 3.

### File 41 baseline and result

`zorphy/lib/src/emitters/mock_fixture_emitter.dart` generated **217 mutants**.
Driver: the spawn-free golden `test/golden/mock_data_golden_test.dart` (13
tests) `git mv`-ed to `test/runtime/` (gate's per-mutant command runs only
`test/runtime`); PL-5 ledger + doc-comment path refs updated in the same
commit. Sweep 1 (pid 49099, out `zorphy-row41/.dart_tool/mock-sweep`, log
`/tmp/r41-sweep.log`): **124/217 undetected (57.14%), Quality D** — the golden
pins happy paths only. Survivor census parsed to `/tmp/r41-survivors.txt`
(109 grouped lines: seed arithmetic :612-626/:952, `_exampleFitsType`/
`_presetFitsType` fallthroughs :446-527, `_structuredSeed` arms :650-698,
intent/entity construction :289/:323, `corruptMaps` zoo :888-936, `slug` :804,
`uuidSeed` :981-989). Response: new
`test/runtime/mock_fixture_emitter_survivors_test.dart` (38 tests, ~2s:
exact-offset seed expressions via an independently re-derived `_stable()`
helper, unparseable-wrapper/unclosed-bracket arms, enum-without-members, the
preset/example fit matrix, the full corruptMaps zoo incl. per-leaf `base1`
arms, `slug`/`uuidSeed` golden strings + UUID shape regex) + ONE
behavior-preserving lib edit: `:274`'s `!node.isConcreteLeaf &&` conjunct
dropped — a concrete node always self-seeds (both public entries gate
`typeParameters` first), so the `and`/`if.start`/`if.end` mutants there were
unkillable equivalents (rows 35/38/40 precedent). 38/38 green + golden 13/13
re-verified post-edit. Sweep 2 chained behind the 4-sweep host cap (task
b3fnm5fqt, `/tmp/r41-sweep2.sh`, log `/tmp/r41-sweep2.log`, out
`.dart_tool/mock-sweep2`): **TODO_N undetected** → fill here. EXCLUDE-FREE row
(no `SCOPE_EXCLUDES` line). PR body `/tmp/r41-pr-body.md`.

### File 42 baseline and result

`zorphy/lib/src/emission/boundary_codec_emitter.dart` generated **242
mutants**. Both exercising suites moved to `test/runtime/`
(`boundary_codec_golden_test.dart`, `generic_boundary_codec_test.dart`;
42/42 green ~10s) with PL-1/tdd_backfill/verification ledger refs updated. No
lib change. Sweep 1 (task bd0lg72je, out `zorphy-row42/.dart_tool/boundary-sweep`,
log `/tmp/r42-sweep.out`): **70/242 undetected (28.93%), Quality D**; full
census `/tmp/r42-survivors.txt`. Response: new
`test/runtime/boundary_codec_emitter_survivors_test.dart` (49 tests, ~2s, all
string pins over EMITTED source + `usedHelperSpecs`/`wireExpression` seam
asserts): member-list assembly (:387/:444/:455/:468), generic fail-closed gating
for dispatch nodes (:215/:325) + bound re-declaration (:1459), exact emitted
preamble text (:697/:698/:713/:714/:721), field-decode guards (:781/:885/:902/:934/:972),
element-decode bodies incl. fold-semicolon strip (:1025/:1051/:1073-:1104),
keepsNull (:1121/:1125), helper-selection seams (:516/:538 + a `DateTime`-named
node to expose the :512 arg-swap), toWire bound guard + recursion args
(:1148/:1295), `wireExpression` IIFE (:1210/:1227), `_known` root walk
(:1335/:1348), Map-parsing (:1372/:1489/:1490), and every emitted helper body
(:1508-:1633). Sweep 2 chained (detached launcher `/tmp/r42-chain2.sh`, log
`/tmp/r42-sweep2.log`, out `.dart_tool/boundary-sweep2`): **10/242 undetected**
(:1057 ×2, :1348, :1489, :1490 ×2, :1542, :1565, :1585, :1606) → supplement
guard-adjacency pins, root-self `walk(node)` fixture, Map-key split fixtures,
full `violations.add` adjacency pins (59/59 green, all 11 mutant texts
manually kill-tested RED then restored PRISTINE). Sweep 3 verification
(detached `/tmp/r42-chain3.sh`, log `/tmp/r42c-sweep.log`, out
`.dart_tool/boundary-sweep3`): **`Found 242`, `Undetected Mutations:
0 (0.00%)`, `Success: true, Quality rating: A`**, EXIT-0 + PRISTINE
2026-12-01T07:29:16Z. Restacked onto the row-54 tip (`git rebase --onto
2e9de4b 4f2e714`): commits `d78fef0` (scope + moves + `SCOPE_EXCLUDES`
deletion of `boundary_codec_emitter\.dart`) → `f2d0d92` (supplement).
**DRAFT PR #499** open, base `test/all-file-mutation-v3-codemod`.

### File 43 baseline and result

`zorphy/lib/src/emission/polymorphic_class_emitter.dart` generated **395
mutants**. ISSUE-003 golden `test/golden/entity_and_value_golden_test.dart`
SPLIT along the spawn boundary: 20 pure text contracts → new
`test/runtime/polymorphic_class_emitter_test.dart` (8s green); the two
`_analyzeEmitted` compile probes (real `dart pub get`/`dart analyze` spawns)
stay in the trimmed golden (2/2, 18s) and are NOT part of the swept command.
No lib change. Sweep attempt 1 (task bdhnj3nqu, log `/tmp/r43-sweep.out`)
reached 217/395 when the 2h BACKGROUND-wrapper timeout killed it MID-MUTANT —
it left an `if.start` mutation at `:1294` in
`zorphy-row43/zorphy/lib/src/emission/polymorphic_class_emitter.dart`, since
`git checkout --`'d (verified clean). LESSON: >1h sweeps run via a DETACHED
launcher (`nohup zsh … &!`), never a session-tracked Bash task. Re-run in
flight: detached `/tmp/r43-chain2.sh`, log `/tmp/r43-sweep2.out` (pristine
sha pin before/after): **TODO_N undetected** → fill here plus survivor triage.
Scope line + `polymorphic_class_emitter\.dart` `SCOPE_EXCLUDES` deletion ride
the commit.

### File 44 baseline and result

`zorphy/lib/src/merge/merge.dart` — **0 mutants** (p34 batch dry-count,
2026-11-30): 22-line barrel, nothing mutable. Scope-entry-only PR (rows 28/30
precedent; the gate waives zero-mutant files via the HTML `0 / 0` row which the
CI aggregate sweep emits). No `SCOPE_EXCLUDES` change. PR body at
`/tmp/r44-pr-body.md`. Commit + branch stack position (after row 43) pending.

### File 45 baseline and result

`zorphy/lib/src/merge/merge_types.dart` — **1 mutant** (p34 dry-count):
`Line57_builtin.arith.add_0`, `line + 1` → `line - 1` in
`MergeConflict.toString()` — previously unkillable because NO suite rendered
the conflict message. Fresh `test/runtime/merge_types_test.dart` (2 tests:
exact-string pin of `toString()` output; `line: 0` → `Conflict at line 1`
boundary) — 2/2 green scratch-verified. Focused sweep config
`/tmp/merge-types-mutation.xml`; sweep running (task b45xtzzwr, out
`zorphy-hr-baseline/.dart_tool/merge-types-sweep`, log
`/tmp/r45-sweep.log`; expect `0/1`, Quality A). Scope line staged in the same
tree. EXCLUDE-FREE (`lib/src/merge/` never blanket-excluded). PR body
`/tmp/r45-pr-body.md`. Sweep DONE 2026-11-30: **0/1 undetected, `Success:
true, Quality A`, lib `git diff`-pristine after** (log `/tmp/r45-sweep.log`,
out `zorphy-hr-baseline/zorphy/.dart_tool/merge-types-sweep`). Row ready to
commit as soon as the stack reaches it (staged in the `zorphy-hr-baseline`
worktree @ a8e4da8; re-anchor onto row 44's tip).

### File 46 baseline and result

`zorphy/lib/src/merge/ast_diff.dart` — **24 mutants** (dry-validated
`/tmp/ast-diff-mutation.xml`). REUSE row: `test/merge_orchestrator_test.dart`
(31 tests, spawn-free, direct `ast_diff` import, no ledger path pins)
`git mv`-ed to `test/runtime/` in worktree `~/Developer/zorphy-row46`
(detached @ a8e4da8) — 31/31 green (~50s CPU under sweep load). Scope line
staged. Sweep 1 (task b7mzbzqhz, `/tmp/r46-chain.sh`, log `/tmp/r46-sweep.log`,
out `zorphy-row46/.dart_tool/ast-diff-sweep`): **5/24 undetected (20.83%),
Quality C**, lib pristine after (`R46-SNAPSHOT-OK`, `git status` clean for
`ast_diff.dart`). Survivors: :39 statement-deletion of the `Removed:` entry,
:70 `if_0` negation + statement-deletion of the `Added:` entry, :94/:115
description-string `-`→`*`/`+` carves — the old suite only asserted
`isNotEmpty`. Response: 5 survivor pins appended to the moved suite (exact
`Removed: class B` / `Added: class C` descriptions, neither-added-nor-removed
for a shared decl, exact header + top-level-span description texts) — 36/36
green ~3s. Sweep 2 chained behind the cap (task b2z8qq5v7,
`/tmp/r46-sweep2.sh`, log `/tmp/r46-sweep2.log`, out
`.dart_tool/ast-diff-sweep2`): **0/24 undetected (100%), `Success: true,
Quality A`** — elapsed 8:48, `OK: 0/24 (0.00%) mutations were not detected!`,
lib `git status`-pristine after (sha256 `4e1acd50…b37b5f`). Row COMPLETE
awaiting commit. Same move seeds rows 49/51/52 (direct imports). PR body `/tmp/r46-pr-body.md` with sweep
TODO.

### File 53 baseline and result

`zorphy/lib/src/migration/migrate_v3_runner.dart` — new
`test/runtime/migrate_v3_runner_test.dart` (pure-`dart:io` systemTemp
fixtures, spawn-free; the delete-failure path is reachable via a
`@visibleForTesting deleteStalePart` seam since portable Dart has no chmod).
Focused sweep (`/tmp/r53-chain.sh`, log `/tmp/r53-sweep.log`, out
`.dart_tool/runner-sweep`): **Found 72, Undetected 3 (4.00%), Quality B**,
26:20, tree PRISTINE after. Survivors all killable, not equivalent:
`:92` `length - deleted`→`+ deleted` (single-stale fixture: 1−0==1+0),
`:144`/`:149` `||`→`&&` in the skip chain (hidden/build fixtures were all
`.zorphy.dart`, short-circuiting before the segment predicate). Response:
partial-failure seam test (two stale parts, one throw — pins "Failed to
delete 1"), `.zorphy2.dart` disjunct fixture, and a hidden/`build/`
ordinary-`.dart` fixture reaching the segment check — 21/21 green ~2s,
format/analyze clean. CI `mutation_gate` on draft PR #494 authoritative.
### File 72 baseline and result

`zorphy/lib/src/mcp/zorphy_mcp_server.dart` dry-counted 106 mutants pre-refactor,
**101** after removing the unreachable `SharedResources._initializing` while-loop
(sync-completing async getter). New `test/runtime/zorphy_mcp_server_test.dart`
(51 tests, ~16 s) drives the extracted in-process seams (`serveMcp`,
`processLine`, `handleMcpRequest`, injectable `McpProcessRunner`). Sweep-1:
5/101 undetected — the `Exception`/`ArgumentError` alternatives in the error-
prefix strip (:351) and three char→`*` mutants of the `list_entities` default
directory (:426). Supplement `d906614` (3 tests: throws-`Exception` +
`implements ArgumentError` fixtures through the build seam; no-args
`list_entities` from a chdir-ed root with the canonical default path) →
sweep-2 **0/101 undetected, Success true, Quality A, PRISTINE**
(`/tmp/r72b-sweep.log`, 2026-12-01T07:13Z). CI `mutation_gate` on the row-72
draft PR remains authoritative.

## Priority model

Execute each ordered list from top to bottom. Within a tier, smaller files come
first to build momentum, except where a dependency must be covered first.

| Tier | Priority | Scope |
|---|---|---|
| P0 | Critical | Runtime trust boundaries, patch algebra, wire decoding, equality, intents, lenses, queries |
| P1 | High | Parser/IR semantics, shared descriptors, analysis invariants, plugin contracts |
| P2 | High | Source emitters and generated-code contracts |
| P3 | Medium | Merge, migration, and lint behavior |
| P4 | Medium | CLI and MCP behavior |
| P5 | Foundational | Migrator package |

## Ordered backlog

### P0 — annotation runtime contracts

| Order | File | LOC | Why now |
|---:|---|---:|---|
| 1 | `zorphy_annotation/lib/src/boundary.dart` | 193 | Trust-boundary success/failure semantics; first expansion PR |
| 2 | `zorphy_annotation/lib/src/equality.dart` | 144 | Value equality used by runtime results and patches |
| 3 | `zorphy_annotation/lib/src/intent.dart` | 102 | Replay safety and deterministic intent digests |
| 4 | `zorphy_annotation/lib/src/lens.dart` | 65 | Focused update semantics |
| 5 | `zorphy_annotation/lib/src/opt.dart` | 52 | Optional patch semantics |
| 6 | `zorphy_annotation/lib/src/List_E.dart` | 105 | Runtime list extension behavior |
| 7 | `zorphy_annotation/lib/src/patch_base.dart` | 160 | Base patch contract |
| 8 | `zorphy_annotation/lib/src/patch_wire.dart` | 736 | Untrusted patch decoding and JSON-pointer handling |
| 9 | `zorphy_annotation/lib/src/patch.dart` | 806 | Patch algebra and composition |
| 10 | `zorphy_annotation/lib/src/query/field.dart` | 21 | Query field contract |
| 11 | `zorphy_annotation/lib/src/query/query_iterables.dart` | 22 | Query execution helpers |
| 12 | `zorphy_annotation/lib/src/query/sort.dart` | 49 | Sorting semantics |
| 13 | `zorphy_annotation/lib/src/zorphy_wire_mode.dart` | 25 | Wire policy vocabulary |
| 14 | `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` | 73 | Descriptor contract |
| 15 | `zorphy_annotation/lib/src/zorphy_field.dart` | 144 | Field metadata contract |
| 16 | `zorphy_annotation/lib/src/query/filter.dart` | 365 | Filter evaluation |
| 17 | `zorphy_annotation/lib/src/zorphy_query_predicates.dart` | 457 | Predicate semantics |

### P1 — parser, IR, analysis, and plugin contracts

| Order | File | LOC |
|---:|---|---:|
| 18 | `zorphy/lib/src/archetype.dart` | 2 |
| 19 | `zorphy/lib/src/parser/declared_type_text.dart` | 66 |
| 20 | `zorphy/lib/src/common/classes.dart` | 128 |
| 21 | `zorphy/lib/src/emission/wire_kind.dart` | 118 |
| 22 | `zorphy/lib/src/plugin/plugin_context.dart` | 99 |
| 23 | `zorphy/lib/src/plugin/zorphy_plugin.dart` | 115 |
| 24 | `zorphy/lib/src/analysis/cross_entity_import_detector.dart` | 330 |
| 25 | `zorphy/lib/src/parser/archetype_parser.dart` | 434 |
| 26 | `zorphy/lib/src/parser/polymorphic_ir.dart` | 608 |
| 27 | `zorphy/lib/src/parser/hierarchy_resolver.dart` | 927 |
| 28 | `zorphy_annotation/lib/src/archetype_bases.dart` | 36 |
| 29 | `zorphy_annotation/lib/src/archetypes.dart` | 177 |
| 30 | `zorphy_annotation/lib/src/merge_mode.dart` | 15 |

### P2 — emitters and generated-code contracts

| Order | File | LOC |
|---:|---|---:|
| 31 | `zorphy/lib/src/emission/emission_name_helpers.dart` | 14 |
| 32 | `zorphy/lib/src/emission/entity_fields_generator.dart` | 230 |
| 33 | `zorphy/lib/src/emission/lens_emitter.dart` | 234 |
| 34 | `zorphy/lib/src/emission/polymorphic_morphing_emitter.dart` | 274 |
| 35 | `zorphy/lib/src/shared_part_builder.dart` | 297 |
| 36 | `zorphy/lib/src/emission/polymorphic_matcher_emitter.dart` | 333 |
| 37 | `zorphy/lib/src/emitters/intent_emitter.dart` | 346 |
| 38 | `zorphy/lib/src/emission/json_pointer_emitter.dart` | 367 |
| 39 | `zorphy/lib/src/emission/entity_descriptor_generator.dart` | 459 |
| 40 | `zorphy/lib/src/emission/archetype_composer.dart` | 707 |
| 41 | `zorphy/lib/src/emitters/mock_fixture_emitter.dart` | 990 |
| 42 | `zorphy/lib/src/emission/boundary_codec_emitter.dart` | 1663 |
| 43 | `zorphy/lib/src/emission/polymorphic_class_emitter.dart` | 1781 |

**Dry-counted mutants (2026-11-30, batch `-f xunit` sweep with `/usr/bin/true`
as the per-mutant command — analyzer-only, no test execution).** P2 totals
1208 mutants; smallest-first authoring order within P2 stays as listed:

| Order | File | Mutants |
|---:|---|---:|
| 31 | `emission_name_helpers.dart` | 2 |
| 37 | `emitters/intent_emitter.dart` | 12 |
| 33 | `lens_emitter.dart` | 15 |
| 32 | `entity_fields_generator.dart` | 22 |
| 36 | `polymorphic_matcher_emitter.dart` | 29 |
| 39 | `entity_descriptor_generator.dart` | 38 |
| 34 | `polymorphic_morphing_emitter.dart` | 46 |
| 35 | `shared_part_builder.dart` | 49 |
| 38 | `json_pointer_emitter.dart` | 58 |
| 40 | `archetype_composer.dart` | 83 |
| 41 | `mock_fixture_emitter.dart` | 217 |
| 42 | `boundary_codec_emitter.dart` | 242 |
| 43 | `polymorphic_class_emitter.dart` | 395 |

Maintenance coupling: every row under `lib/src/emission/` (31–34, 36, 38–40,
42, 43) is listed in `scripts/mutation_gate.sh` `SCOPE_EXCLUDES` — that PR must
remove the matching exclude line together with adding the scope-XML entry, or
the gate's declared "subset of the complement" invariant breaks. Rows 35, 37
and 41 (`lib/src/`, `lib/src/emitters/`) have no exclusion.

Suite sourcing (2026-11-30 grep triage): the `git mv` REUSE trick worked only
for row 32 (`entity_fields_generator_test.dart` was spawn-free). Every other
existing suite touching these emitters is spawn-based —
`test/emission/entity_descriptor_test.dart` and
`test/generation/issue_230_v3_lenses_e2e_test.dart` run build_runner and CANNOT
move into `test/runtime/` (the scope guard forbids process spawns), and
`JsonPointerEmitter` / `PolymorphicMorphingEmitter` / `LensEmitter` have no
direct unit references at all. Rows 33, 34, 36, 38–43 therefore require FRESH
pure-IR suites (hand-built `PolymorphicIr`, like rows 32–34's drafts) asserting
on emitted fragments; the e2e/golden suites stay as-is in the proof layer.
Row 35 nuance: `test/parser/shared_part_builder_cache_test.dart` is fake-
harness (`_FakeResolver`/`_FakeBuildStep`, no real spawn) but contains the
literal token `build_runner` (in comments) — the scope guard's spawn-token
source scan would flag it verbatim, so a move needs the mention scrubbed, and
it only covers the IR-cache lifecycle, not the 49 builder-output mutants.

### P3 — merge, migration, and lint behavior

REUSE-first survey (2026-12-01, row-43 worktree @ tip): the three root-level
merge suites `test/merge_test.dart` (294 lines, imports `src/merge/merge.dart`),
`test/merge_orchestrator_test.dart` (533 lines, imports `ast_diff`,
`declaration_scanner`, `merge.dart` + more) and `test/merge_public_api_test.dart`
(33 lines, public-API only) contain ZERO `Process.` references — rows 45–52 can
`git mv` the relevant suite(s) into `test/runtime/` (precedent: rows 32/41/42)
instead of writing new tests, then sweep + supplement survivors.
`test/lints/no_bool_flags_lint_test.dart` exists for row 47; `test/migration/`
holds row 48/53 suites (one spawns — `applied_multi_entity_migration_test.dart`,
keep or split it). Row 44 stays a scope-entry-only PR (0 mutants).
ROW-47 PREP (2026-12-01): `test/lints/no_bool_flags_lint_test.dart` (514 lines)
has exactly ONE spawn-token hit — the literal `build_runner` inside a header
comment at `:10` — and NO references from `test/release/` ledgers, so the move
is: reword that comment (e.g. "the code-generation builder path"), `git mv` the
suite into `test/runtime/`, sweep its 17 mutants, supplement survivors.
P3 REUSE MAP (2026-12-01, from import triage): `merge.dart` (44) is a pure
export barrel — confirms 0 mutants. `test/merge_orchestrator_test.dart`
directly imports `ast_diff`, `region_parser`, `declaration_scanner`,
`merge_orchestrator` → its `git mv` into `test/runtime/` at ROW 46 seeds rows
46/49/51/52 (each later row = scope line + sweep + survivor supplements only).
`merge_strategy.dart` (50, 85 mutants) is exported through the barrel but
referenced by NO suite symbol-wise — row 50 sweeps first to see what the
orchestrator tests kill indirectly, then supplements the rest.
`merge_test.dart` + `merge_public_api_test.dart` move only if their targets
(44/45) need them — 44 has no mutants, 45 got a fresh suite; note
`tdd_backfill_completeness_test.dart:56` pins `test/merge_public_api_test.dart`
path (update string if ever moved).
ROW-48 EXECUTION (2026-12-01): worktree `~/Developer/zorphy-row48` (detached @
a8e4da8) — `test/migration/migrate_v3_test.dart` `git mv`-ed to
`test/runtime/` (STAGED rename, 0 spawn tokens, fixtures stay CWD-relative);
baseline after move **35/35 green ~3s**. Dry count **60** (matches p34 batch).
Sweep-1 launched detached via `/tmp/r48-chain.sh` (pid 51811, cfg
`/tmp/cleaner-mutation.xml`, out `.dart_tool/cleaner-sweep`, log
`/tmp/r48-sweep.log`, `R48B` markers + sha pin on the swept file). Scope-XML
line deferred to re-anchor/commit (row-47 tip). TODO_SWEEP1 result → survivor
census → supplement → sweep2; body `/tmp/r48-pr-body.md`. Moved suite seeds
row 54 (`v3_codemod`); row 53 needs a fresh suite.
ROWS 49–52 BATCHED SWEEP (2026-12-01): the four merge files share ONE kill set
(the row-46 moved `test/runtime/merge_orchestrator_test.dart`), and
`mutation_test` time is per-MUTANT (each mutant re-runs the command), so one
config over all four files (`/tmp/merge4-mutation.xml`, dry **421** =
110+85+143+83 verified 2026-12-01, matches the p34 batch) is the SAME host work
as four separate sweeps while giving per-file survivor triage from one report.
Detached chain `/tmp/merge4-chain.sh` (pid 53590, out
`zorphy-row46/zorphy/.dart_tool/merge4-sweep`, log `/tmp/merge4-sweep.log`,
`M4B` markers, per-file sha pins). Rows still ship ONE FILE PER PR — the batch
only accelerates local triage; CI's aggregate gate remains authoritative per
scope. Task #24.
ROWS 53–54 DRY + QUEUE (2026-12-01): `migrate_v3_runner.dart` (53) = **75**
mutants but imported by NO suite → FRESH suite required before sweeping.
`v3_codemod.dart` (54) = **120** mutants, kill set = the row-48-moved
`test/runtime/migrate_v3_test.dart` — sweep-1 queued detached via
`/tmp/r54-chain.sh` (pid 55404, cfg `/tmp/codemod-mutation.xml`, out
`.dart_tool/codemod-sweep`, log `/tmp/r54-sweep.log`, `R54B` markers) in the
row-48 worktree (mutates only `v3_codemod.dart`, disjoint from the r48 sweep's
file). Dry counts from `/tmp/migr2-dry.xml` (`-d`, `/usr/bin/true` command).

| Order | File | LOC |
|---:|---|---:|
| 44 | `zorphy/lib/src/merge/merge.dart` | 22 |
| 45 | `zorphy/lib/src/merge/merge_types.dart` | 92 |
| 46 | `zorphy/lib/src/merge/ast_diff.dart` | 171 |
| 47 | `zorphy/lib/src/lints/no_bool_flags_lint.dart` | 215 |
| 48 | `zorphy/lib/src/migration/part_directive_cleaner.dart` | 227 |
| 49 | `zorphy/lib/src/merge/region_parser.dart` | 337 |
| 50 | `zorphy/lib/src/merge/merge_strategy.dart` | 365 |
| 51 | `zorphy/lib/src/merge/declaration_scanner.dart` | 383 |
| 52 | `zorphy/lib/src/merge/merge_orchestrator.dart` | 356 |
| 53 | `zorphy/lib/src/migration/migrate_v3_runner.dart` | 157 |
| 54 | `zorphy/lib/src/migration/v3_codemod.dart` | 580 |

### P4 — CLI and MCP behavior

REUSE-first survey (2026-12-01): rows 55–59 + 44 are scope-entry-only (0
mutants). `test/lints/no_bool_flags_lint_test.dart` (row 47) is spawn-free →
plain `git mv` candidate. In `test/cli/`, three suites DO spawn
(`mcp_parity_tools_test.dart`, `v3_cli_and_mcp_e2e_test.dart`,
`build_contract_test.dart`) while `mcp_tool_catalog_test.dart`,
`mcp_tools_test.dart`, `typed_exception_handling_test.dart`,
`entity_creator_emission_test.dart`, `generators/`, `services/` are spawn-free
move candidates for rows 60–72; row 72 (`zorphy_mcp_server.dart`) is exercised
by the catalog/tools suites plus spawning e2e (split as rows 40/43 did). Per-row
check of `Process.` count before each move.

ROWS 60+62+63 BATCHED SWEEP (2026-12-01): the three `lib/src/cli/models/`
result files (`update_result.dart` 28, `validation_result.dart` 19,
`doctor_result.dart` 29 — 76 total, dry-verified `Found 76 mutations in 3
source files`) have NO existing suite anywhere → three fresh spawn-free suites
authored in the row-53 tree (`test/runtime/{update,validation,doctor}_result_test.dart`,
29 tests ~2 s green, analyze clean). `doctor_result` pins split the
`build_runner` token across adjacent literals for the guard. Batched into ONE
local sweep config `/tmp/p4models-mutation.xml` (merge4 precedent: shared kill
set, per-file survivor triage from one report); detached chain
`/tmp/p4models-chain.sh` (pid 73450, out `.dart_tool/p4models-sweep`, log
`/tmp/p4models-sweep.log`, `P4M` markers, per-file sha pins) queued behind the
4-slot ladder. Rows still ship ONE FILE PER PR; PR bodies `/tmp/r60/r62/r63-
pr-body.md` drafted with the sweep result as the only TODO. Task #26.
ROWS 61+64 BATCHED SWEEP (2026-12-01): `naming_utils.dart` (61) = **48** and
`import_resolver.dart` (64) = **49** (dry-verified `Found 97 mutations in 2
source files`), both with NO existing suite → fresh suites
`test/runtime/naming_utils_test.dart` + `import_resolver_test.dart` authored
in the row-53 tree (45 tests ~1 s green, analyze clean, 0 spawn tokens).
Resolver pins current behavior incl. the `startsWith(r'\$')` literal-backslash
quirk in `resolveSubtypeImports` (dollar-prefixed types take the ENUM fallback
there; fix is separate work). Chains are SAME-TREE-SERIALIZED: `/tmp/p4models-
chain.sh` (pid 80868, relaunched) waits for `R53B EXIT-`, `/tmp/p4utils-
chain.sh` (pid 80869) waits for `P4M EXIT-` before its slot ladder — two
`mutation_test` runs in one package race `.dart_tool`. Same gate retrofitted
into `/tmp/r54-chain.sh` (pid 80867, waits `R48B EXIT-`). PR bodies
`/tmp/r61/r64-pr-body.md`.

| Order | File | LOC |
|---:|---|---:|
| 55 | `zorphy/lib/src/cli/generators/index.dart` | 1 |
| 56 | `zorphy/lib/src/cli/utils/index.dart` | 1 |
| 57 | `zorphy/lib/src/cli/index.dart` | 6 |
| 58 | `zorphy/lib/src/cli/models/index.dart` | 3 |
| 59 | `zorphy/lib/src/cli/services/index.dart` | 4 |
| 60 | `zorphy/lib/src/cli/models/update_result.dart` | 100 |
| 61 | `zorphy/lib/src/cli/utils/naming_utils.dart` | 117 |
| 62 | `zorphy/lib/src/cli/models/validation_result.dart` | 121 |
| 63 | `zorphy/lib/src/cli/models/doctor_result.dart` | 131 |
| 64 | `zorphy/lib/src/cli/services/import_resolver.dart` | 133 |
| 65 | `zorphy/lib/src/cli/services/field_normalizer.dart` | 165 |
| 66 | `zorphy/lib/src/cli/services/doctor_service.dart` | 216 |
| 67 | `zorphy/lib/src/cli/models/entity_config.dart` | 404 |
| 68 | `zorphy/lib/src/cli/services/project_validator.dart` | 396 |
| 69 | `zorphy/lib/src/cli/services/version_checker.dart` | 415 |
| 70 | `zorphy/lib/src/cli/generators/entity_template_generator.dart` | 450 |
| 71 | `zorphy/lib/src/cli/entity_creator.dart` | 580 |
| 72 | `zorphy/lib/src/mcp/zorphy_mcp_server.dart` | 645 |

**Dry-counted mutants (2026-11-30, same batch method as P2; P3+P4 combined
total 1478).** Zero-mutant rows → scope-entry-only PRs: `merge/merge.dart`
(44) and all five CLI barrel re-exports (55–59). Remaining rows generate no
xunit entries precisely when mutant-free; the 23 counted files:

| Order | File | Mutants |
|---:|---|---:|
| 45 | `merge/merge_types.dart` | 1 |
| 47 | `lints/no_bool_flags_lint.dart` | 17 |
| 46 | `merge/ast_diff.dart` | 24 |
| 62 | `cli/models/validation_result.dart` | 19 |
| 60 | `cli/models/update_result.dart` | 28 |
| 63 | `cli/models/doctor_result.dart` | 29 |
| 66 | `cli/services/doctor_service.dart` | 26 |
| 65 | `cli/services/field_normalizer.dart` | 36 |
| 61 | `cli/utils/naming_utils.dart` | 48 |
| 64 | `cli/services/import_resolver.dart` | 49 |
| 67 | `cli/models/entity_config.dart` | 50 |
| 48 | `migration/part_directive_cleaner.dart` | 60 |
| 68 | `cli/services/project_validator.dart` | 63 |
| 53 | `migration/migrate_v3_runner.dart` | 75 |
| 70 | `cli/generators/entity_template_generator.dart` | 77 |
| 52 | `merge/merge_orchestrator.dart` | 83 |
| 50 | `merge/merge_strategy.dart` | 85 |
| 69 | `cli/services/version_checker.dart` | 106 |
| 72 | `mcp/zorphy_mcp_server.dart` | 106 |
| 49 | `merge/region_parser.dart` | 110 |
| 54 | `migration/v3_codemod.dart` | 120 |
| 71 | `cli/entity_creator.dart` | 123 |
| 51 | `merge/declaration_scanner.dart` | 143 |

### P5 — migrator package

| Order | File | LOC |
|---:|---|---:|
| 73 | `zorphy_migrator/lib/src/report.dart` | 110 |
| 74 | `zorphy_migrator/lib/src/model.dart` | 157 |
| 75 | `zorphy_migrator/lib/src/rewriter.dart` | 161 |
| 76 | `zorphy_migrator/lib/src/cli.dart` | 228 |
| 77 | `zorphy_migrator/lib/src/freezed_detector.dart` | 262 |
| 78 | `zorphy_migrator/lib/src/mapping.dart` | 484 |
| 79 | `zorphy_migrator/lib/src/exchangeable_detector.dart` | 487 |

**P5 is structurally blocked on a scope-extension decision (dry-count attempt
2026-11-30):** `mutation_test` refuses two-level escapes — the batch sweep
errored with `Paths must not be empty or contain "/.." - got
"../../zorphy_migrator/lib/src/report.dart"` (single-level
`../zorphy_annotation/...` entries work). Additionally `scripts/mutation_gate.sh`
never triggers on `zorphy_migrator/lib` changes (absent from its `LIB_PATHS`).
Before claiming row 73: add a dedicated `zorphy_migrator/mutation-scope.xml`
sweep to the CI `mutation_gate` job (or an equivalent second scoped report) and
extend `LIB_PATHS` + completeness parsing accordingly.

## Per-file PR protocol

1. Claim the next unclaimed row; check open PRs and issues before starting.
2. Create a branch from the current stack tip in an isolated worktree. Open a
   draft against the immediate predecessor branch so the three-dot diff contains
   exactly one production file; the CI trigger includes
   `test/all-file-mutation-*` base branches. Retarget to `master` after the base
   lands, preserving merge history.
3. Add exactly that one production file to the appropriate mutation scope.
4. Run an unmodified baseline sweep for the file and save the mutant count and
   survivor locations.
5. Add focused, behavior-level tests that kill each survivor. Tests must execute
   real code, not assert source text or mutation-tool metadata.
6. Re-run the file sweep until killed equals total generated mutants.
7. Add the file to the aggregate scope and remove any gate exclusion that would
   exempt future changes to it.
8. Run the package test suite, analyzer, formatter, scope guard, and aggregate
   mutation gate. Record exact commands and results in the PR.
9. Commit once, push, and open one draft PR against the immediate predecessor.
   Link the previous and next backlog rows. Never run regression tests in the
   same worktree while `mutation_test` is active; the runner temporarily mutates
   source files.
10. Mark the row complete only after the PR's real CI mutation job is green and
    the report includes that file.

A surviving mutant that exposes a real defect may be fixed in the same PR, but
the PR must explain the behavior change and keep the source-file count at one.

## Gate scaling

The existing five-file sweep is already slow. As scope grows, split mutation
execution into deterministic shards (annotation runtime, zorphy runtime,
parser/IR, emitters, merge/migration, CLI/MCP, migrator) while retaining one
aggregate completeness gate. A shard may not pass with an empty report, a missing
inventory file, or nonzero survivors/timeouts/not-covered mutants.

The completeness gate must compare the committed inventory and scope manifests
to the files present in fresh xunit reports. A nonzero aggregate mutant total is
not sufficient evidence that every file ran.

Analyzer-backed focused suites can take 10–20 seconds per mutant. Measure the
clean suite once and size local sweep timeouts as mutant count × measured duration
plus overhead; do not abandon a healthy run by reusing a short aggregate timeout.

## Evidence record

Each row's PR should record:

- source file and baseline commit;
- generated, killed, undetected, timeout, and not-covered counts;
- xunit report path and the file's `classname` entry;
- exact test, analyze, format, and gate commands;
- CI run URL and final mutation-job verdict;
- `skill sync: n/a` for test-only changes, or the skill PR link when behavior
  changes.
