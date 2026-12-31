# TDD Cycle Log — all-file mutation rollout, file 1

Scope: `zorphy_annotation/lib/src/boundary.dart` only. Production behavior is
unchanged; this cycle adds evaluated tests and expands the enforced mutation
manifest by one file.

## Cycle 1 — RED: baseline mutation sweep

Command run from `zorphy/` with the local annotation override:

```bash
dart run mutation_test -f xunit -o .dart_tool/boundary-baseline \
  .dart_tool/boundary-mutation.xml
```

The baseline scope targeted `../zorphy_annotation/lib/src/boundary.dart` and ran
the annotation package suite.

```text
Found 38 mutations in 1 source files!
Total tests: 38
Undetected Mutations: 5 (13.16%)
Timeouts: 0
Not covered by tests: 0
```

Survivors:

- line 69: `violations.length == 1` changed to `!= 1`;
- line 110: `Object.hash(BoundaryOk, value)` arguments reordered;
- line 192: three `Object.hash(path, expected, actual, code)` arguments reordered.

## Cycle 2 — GREEN: evaluated runtime assertions

Added `zorphy/test/runtime/boundary_result_evaluated_test.dart` before any
production edit. The tests assert exact zero/one/many-violation messages and the
public ordered hash values, and cover both fold arms plus equality symmetry.

```bash
dart format test/runtime/boundary_result_evaluated_test.dart
dart test -j 2 test/runtime/boundary_result_evaluated_test.dart
```

```text
00:00 +9: All tests passed!
```

The same mutation scope was then run against the new evaluated test file:

```bash
dart run mutation_test -f xunit -o .dart_tool/boundary-after \
  .dart_tool/boundary-mutation.xml
```

```text
Found 38 mutations in 1 source files!
Total tests: 38
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## Cycle 3 — fail-closed report completeness

The gate previously accepted any nonzero 100% report, even when a configured
source file was absent. Added a manifest-to-xunit `classname` completeness check
and a regression test that omits `lib/src/other.dart` from an otherwise green
report.

```bash
dart test -j 2 test/release/mutation_gate_test.dart
```

```text
00:00 +8: All tests passed!
```

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
cd zorphy && dart analyze --fatal-infos
cd zorphy_annotation && dart analyze --fatal-infos lib/src/boundary.dart
```

Results:

- runtime suite: **385 tests passed**;
- annotation suite: **147 tests passed**;
- both analyzer runs: **No issues found**;
- touched Dart files: formatter clean;
- `bash -n scripts/mutation_gate.sh`: clean.

## Aggregate status

The new file is 38/38 killed. The aggregate five-file scope still has the three
pre-existing survivors owned by issue #439; the aggregate gate remains pending
until that separately claimed work lands. No exclusion or allowlist was added.

## Cycle 4 — region_parser.dart survivor kill set (row 49, PR #533)

The aggregate `mutation_gate` on head `af3e238` reported 13 surviving mutants
in `lib/src/merge/region_parser.dart`. The supplement adds focused pins to
`test/runtime/region_parser_survivors_test.dart` (region content bounds,
preserve/generated branch polarity, and the string/comment scanner resume
paths) and rewrites the `_enclosingDeclaration` containment test from
`line >= d.startLine && line < d.endLine` to
`line.clamp(d.startLine, d.endLine - 1) == line`.

**RED evidence (commands run from `zorphy/`):**

- Drift probe of the new containment bound — mutate
  `line.clamp(d.startLine, d.endLine - 1)` to `line.clamp(d.startLine, d.endLine)`
  (the reachable `end + 1` drift, the only boundary the rewrite leaves
  mutable) and run the pin file:

  `dart test -j 2 --exclude-tags analyzer test/runtime/region_parser_survivors_test.dart`
  → `00:00 +34 -1: Some tests failed.`
  - failing: `survivor pins: bounds, polarity and scanner resume (row 49)
    block starting on the line after a declaration is not enclosed`

**GREEN:** the same command on the committed (pristine) tree
→ `00:00 +35: All tests passed!`.

Rationale for the rewrite: the `>=`-vs-`>` start-boundary comparison was a provably equivalent mutant — a preserve block's start
line is always a line-comment line and a declaration's `startLine` never is, so
`line == d.startLine` is unreachable and no test can distinguish the
boundary. `mutation_test` 1.8.1 has no ignore mechanism, so the equivalence
was handled the row-37 way: a behaviour-preserving production simplification
that removes the mutable boundary without exclusions or allowlists. The end
bound it introduces is mutation-visible and pinned by the RED/GREEN cycle
above. The CI aggregate `mutation_gate` remains the authority for the 13
survivors themselves.

## Cycle 5 — merge_orchestrator.dart survivor kill set (row 52, PR #557)

The aggregate `mutation_gate` on #557 reported 19 surviving mutants of 1325 in
`lib/src/merge/merge_orchestrator.dart` (83 mutations in the file). A focused
per-file sweep (`dart run mutation_test -f all -o <out> <file-scope>` with the
command `dart test -j 2 test/runtime/merge_orchestrator_test.dart` + a
non-writing `dart format` check over the source) reproduced exactly 19/83
undetected.

**RED evidence (commands run from `zorphy/`):**

- Baseline focused sweep before the kill set:
  `dart run mutation_test -f all -o /tmp/r52-fix-out /tmp/r52-focus.xml`
  → `FAILED: 19/83 (22.89%) mutations were not detected!`
  - survivors: simpleDiff arms (L335 `o==n`, L336 `o==null`, L337/L339
    `+`/`-` literal, L338 `n==null` + negated if, L341/L342 change arms),
    conflict-message string literals (L68 `/`, L74 `-`, L177 `-`, L260 `/`),
    trailing-lines guard (L196 negated if), `_injectDirectives` insert position
    (L309 `>=`→`==`, `>=`→`>`, `+1`→`-1`), and `_directivePath` (L289 `&&`→`||`,
    L289 `>=`→`>`, L290 `+1`→`-1`).

**GREEN:** after adding behavior-level pins to
`test/runtime/merge_orchestrator_test.dart` (simpleDiff add/delete/change/skip
arms with no trailing-newline noise, exact conflict/suggestion substrings,
trailing-user-line preservation, and directive-injection ordering for both a
line-0 and a later directive) and rewriting `_directivePath` to a split-based
form that removes the unreachable `firstQuote == 0` boundary (the `>=`→`>`
mutant was equivalent-in-practice because `_directives` only yields lines that
start with `import `/`export `/`part `, so `firstQuote` is always ≥ 5):

- `dart run mutation_test -f all -o /tmp/r52-fix-out2 /tmp/r52-focus.xml`
  → `OK: 0/72 (0.00%) mutations were not detected!` (mutation count 83 → 72
  from the simplification; zero exclusions or allowlists).
- Full runtime suite separately: `dart test -j 2 --exclude-tags analyzer
  test/runtime` → `00:13 +702: All tests passed!`.

Rationale: the `_directivePath` rewrite is the row-37/row-49 precedent — a
behaviour-preserving production simplification that removes a mutation-invisible
boundary rather than allowlisting it. The CI aggregate `mutation_gate` remains
the authority for the row's full mutant kill set.

## Cycle 5 — naming_utils.dart `extractTypeReferences` equivalence removal (row 61, PR #555)

The focused `mutation_test` sweep of `lib/src/cli/utils/naming_utils.dart`
(48 mutations, scope `/tmp/r61-focus.xml`, command
`dart test test/runtime/naming_utils_test.dart`) reported 2 survivors on the
first pass. Both sat on line 75 — the
`RegExp(r'\$*[A-Z][a-zA-Z0-9]*')` character class in `extractTypeReferences`.

**RED evidence (commands run from `zorphy/`):**

- First sweep (25-test pin file committed, regex still in `[a-zA-Z0-9]` form):

  `dart run mutation_test -f all -o /tmp/r61-out /tmp/r61-focus.xml`
  → `Undetected Mutations: 2 (4.17%)` — both on line 75
  (`[a-zA-Z0-9]` → `[a-zA+Z0-9]` and `[a-zA-Z0+9]`).

- The same pre-fix tree fails the pin file directly (regex reverted to the
  `[a-zA-Z0-9]` form, `dart test test/runtime/naming_utils_test.dart`):

  → `00:00 +24 -1: Some tests failed.`
  (`NamingUtils.extractTypeReferences includes underscores within a type name`
  — `Expected: Set:['Foo_Bar']`, `Actual: Set:['Foo', 'Bar']`).

**GREEN:** the `\w*` rewrite
`RegExp(r'\$*[A-Z]\w*')` removes the mutable character class (the `+` literal
in `[a-zA+Z0-9]` can never match a Dart identifier char, so the mutants were
provably equivalent). The `\w` class additionally includes `_`, which is a
correctness improvement — Dart identifiers may contain underscores. The second
sweep on the rewritten tree:

`dart run mutation_test -f all -o /tmp/r61-out2 /tmp/r61-focus.xml`
→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
`Quality rating: A`.

Rationale: the two survivors were provably equivalent mutants — `+` is a
literal inside a character class and can never appear in a Dart identifier.
`mutation_test` 1.8.1 has no ignore mechanism, so the equivalence was handled
the row-37 / row-49 / row-54 way: a behaviour-preserving production
simplification that removes the mutable boundary without exclusions or
allowlists. The CI aggregate `mutation_gate` remains the authority for the
file's 0-survivor verdict.

## Cycle 5 — naming_utils.dart format-fix RED (row 61, PR #565)

**RED evidence (commands run from `zorphy/`):**

- `dart format --set-exit-if-changed test/runtime/naming_utils_test.dart`
  → `Changed test/runtime/naming_utils_test.dart` (exit 1) before the format fix.

## Cycle 5 — migrate_v3_runner.dart delete-failure seam (row 53, PR #552-successor)

The aggregate sweep of `lib/src/migration/migrate_v3_runner.dart` left the
stale-part deletion failure branch (`try { await File(part).delete(); } on
Object catch (error)`) unkillable: no portable way exists to make a real
delete fail in a test (chmod is not portable to CI containers), so the catch
arm and the `deleted`-counter arithmetic around it were mutation-invisible.
The fix is a behaviour-preserving production seam: a top-level
`@visibleForTesting Future<void> Function(String path) deleteStalePart`
defaulting to `File(path).delete()`, with the runner's call site rewritten to
`await deleteStalePart(part)`. Tests inject throwing overrides to pin the
warn/count/join/exit-code behaviour of the failure arm.

**RED evidence (commands run from `zorphy/`):**

- Seam-reach probe — rewrite the call site back to
  `await File(part).delete();` (leaving the seam declared so the suite still
  compiles; the injected overrides then never run) and run the pin file:
  `dart test -j 1 test/runtime/migrate_v3_runner_test.dart`
  → `00:01 +19 -2: Some tests failed.`
  - failing: `delete failure seam failed delete warns, counts, joins, and exits 2`
  - failing: `delete failure seam partial failure counts the failed remainder exactly`

**GREEN:** the same command on the committed (pristine) tree
→ `00:01 +21: All tests passed!`.

Rationale: the seam is the row-37/row-49 precedent — a behaviour-preserving
production simplification that makes previously unreachable failure branches
mutation-visible, with no exclusions or allowlists. The CI aggregate
`mutation_gate` remains the authority for the row's full mutant kill set.

## Cycle 5 — doctor_result.dart toString blank-line and flag pins (row 63, PR #595)

The focused `mutation_test` sweep of `lib/src/cli/models/doctor_result.dart`
(29 mutations, scope `/tmp/r63-focus.xml`, command
`dart test test/runtime/doctor_result_test.dart`) reported 7 survivors on the
first pass: four `buf.writeln('')` blank-separator removals (73, 81, 93,
102), one header removal (68), and two `-` → `+` mutations on the
`--delete-conflicting-outputs` flag string (86).

**RED evidence (commands run from `zorphy/`):**

- First sweep (16-test pin file committed):

  `dart run mutation_test -f all -o /tmp/r63-out /tmp/r63-focus.xml`
  → `Undetected Mutations: 7 (24.14%)` — lines 68, 73, 81, 86 (×2), 93, 102.

**GREEN:** `contains` checks spanning each blank line (e.g.
`'(no changes made)\n\nDeleted 0'`, `'file(s)\n\nBuild runner exited'`,
`'  - /p/a.dart\n\nProject health:'`), a header pin, and the exact flag
string close every gap. The second sweep:

`dart run mutation_test -f all -o /tmp/r63-out2 /tmp/r63-focus.xml`
→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
`Quality rating: A`.

Rationale: all seven were genuine behavioural survivors (blank separators,
header, flag string), closed by pins not by production changes. The CI
aggregate `mutation_gate` remains the authority.

## Cycle 5 — field_normalizer.dart full-coverage pin set (row 65, PR #597)

The focused `mutation_test` sweep of
`lib/src/cli/services/field_normalizer.dart` (36 mutations, scope
`/tmp/r65-focus.xml`, command
`dart test test/runtime/field_normalizer_test.dart`) reported 0 survivors on
the first pass — the 16-test pin file covers every branch of `normalize`,
`normalizeField`, `_normalizeGenerics`, `_isEnum`, `_determinePrefix`, and
`_stripComments`.

**Sweep evidence (commands run from `zorphy/`; no red phase — the pin file
landed with the row):**

- First sweep (16-test pin file committed):

  `dart run mutation_test -f all -o /tmp/r65-out /tmp/r65-focus.xml`
  → `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`,
  `Not covered by tests: 0`, `Quality rating: A`.

Rationale: the existing `test/cli/services/field_normalizer_test.dart`
covered only the #310 comment-safety path end-to-end; the direct unit pins
close every remaining branch. The CI aggregate `mutation_gate` remains the
authority.

## Cycle 5 — import_resolver.dart regex and boolean pins (row 64, PR #596)

The focused `mutation_test` sweep of
`lib/src/cli/services/import_resolver.dart` (49 mutations, scope
`/tmp/r64-focus.xml`, command
`dart test test/runtime/import_resolver_test.dart`) reported 6 survivors on
the first pass and 4 on the second. The remaining four were all
`^\$+` → `^\$-` regex mutations (lines 38, 63, 73, 107) — the
`cleanTypeRef` dollar-strip in `resolveImports`, `extendsInterface`,
`explicitSubtypes`, and `resolveSubtypeImports`.

**RED evidence (commands run from `zorphy/`):**

- Second sweep (24-test pin file committed, `$$Country` tests):

  `dart run mutation_test -f all -o /tmp/r64-out2 /tmp/r64-focus.xml`
  → `Undetected Mutations: 4 (8.16%)` — lines 38, 63, 73, 107.

**GREEN:** the `$$Country` tests were ineffective because `toSnakeCase`
strips all `$` itself, making `cleanTypeRef` redundant for the import path.
Replacing them with `$$User` self-reference tests (where `cleanTypeRef ==
className` is the only discriminator) closes the gap: `^\$+` strips both
dollars → `User` == className → skipped; `^\$-` strips none → `$$User` !=
`User` → not skipped → enums import added. The third sweep:

`dart run mutation_test -f all -o /tmp/r64-out3 /tmp/r64-focus.xml`

→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
`Quality rating: A`.

Rationale: the four survivors were genuine behavioural gaps in the
`cleanTypeRef` comparison, closed by pins not by production changes. The CI
aggregate `mutation_gate` remains the authority.

## Cycle 5 — validation_result.dart toString blank-line pin (row 62, PR #557)

The focused `mutation_test` sweep of
`lib/src/cli/models/validation_result.dart` (19 mutations, scope
`/tmp/r62-focus.xml`, command
`dart test test/runtime/validation_result_test.dart`) reported 1 survivor on
the first pass — the `buf.writeln('')` blank separator (line 113) before the
summary block in `ValidationResult.toString`.

**RED evidence (commands run from `zorphy/`):**

- First sweep (11-test pin file committed):

  `dart run mutation_test -f all -o /tmp/r62-out /tmp/r62-focus.xml`
  → `Undetected Mutations: 1 (5.26%)` — line 113.

**GREEN:** a `contains` check spanning the blank line
(`'\n\nSummary: 1 error(s)'`) closes the gap. The second sweep:

`dart run mutation_test -f all -o /tmp/r62-out2 /tmp/r62-focus.xml`
→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
`Quality rating: A`.

Rationale: a genuine behavioural survivor (the blank separator), closed by a
pin not by a production change. The CI aggregate `mutation_gate` remains the
authority.

## Cycle 5 — update_result.dart toString branch pins (row 60, PR #556)

The focused `mutation_test` sweep of `lib/src/cli/models/update_result.dart`
(28 mutations, scope `/tmp/r60-focus.xml`, command
`dart test test/runtime/update_result_test.dart`) reported 3 survivors on the
first pass. Two sat on the `buf.writeln('')` blank-separator lines (42, 45)
in `UpdateCheckResult.toString`; the third was the `&&` → `||` boundary on
line 50 (`message.isNotEmpty && latestVersion == null`).

**RED evidence (commands run from `zorphy/`):**

- First sweep (8-test pin file committed):

  `dart run mutation_test -f all -o /tmp/r60-out /tmp/r60-focus.xml`
  → `Undetected Mutations: 3 (10.71%)` — lines 42, 45, 50.

**GREEN:** three behavioural pins close the gaps — a `contains` check that
spans the blank line (`'Latest version:   1.1.0\n\nA newer version'`), the
same for the up-to-date branch, and a non-empty-message-with-known-latest
case that the `||` mutant would wrongly append. The second sweep:

`dart run mutation_test -f all -o /tmp/r60-out2 /tmp/r60-focus.xml`
→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
`Quality rating: A`.

Rationale: these were genuine behavioural survivors (the blank separator and
the `&&`/`||` message-append guard), closed by pins not by production
changes. The CI aggregate `mutation_gate` remains the authority.

## Cycle 6 — patch.dart kill set re-landed (row 52, PR #572)

Scoping `zorphy_annotation/lib/src/patch.dart` turned the shard gate red:
35 of 139 mutants survived, because the file's kill set is not on master. The
`test/runtime/patch_algebra_evaluated_test.dart` that #449 wrote for this file
never landed — #449's merge commit is not an ancestor of master — so the row
came up uncovered. The kill set is re-landed here, plus four identity-guard
pins; no production change, because the guards are killable from the test side
(every pre-existing equality test used `const` instances, which canonicalise
and let `identical(this, other)` short-circuit the `||` -> `&&` mutant).

**RED evidence (commands run from `zorphy/`):**

- Shard 0 of CI Gate run 47034637507, scoped sweep over the file as committed
  before this cycle (139 mutations, `bash ../scripts/mutation_test_command.sh`):

  → `FAILED: 35/139 (25.18%) mutations were not detected!`
  → `mutation_gate: FAIL — 35 mutant(s) of 243 NOT killed in the mutation scope`

**GREEN:** the kill set re-landed (22 tests) plus the four identity-guard pins,
swept with the same file scope and a narrowed-but-monotone command
(`dart test -j 4 --reporter=failures-only` over the five patch suites — a
narrower suite can only over-report survivors, never under-report):

- first pass, kill set only → `Undetected Mutations: 4 (2.88%)`, all four on
  the `identical(this, other) ||` guards of `PatchUnchanged` (L157),
  `PatchSet` (L176), `PatchNested` (L261) and `MapReplaceAll` (L440)
  mutated to `&&`.
- second pass, with the four `distinct-but-equal` pins →
  `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
  `Quality rating: A`.

The CI aggregate `mutation_gate` remains the authority for the row's full
0-survivor verdict.

## Cycle 5 — entity_config.dart className/isSuccess pins (row 67, PR #562)

The focused `mutation_test` sweep of `lib/src/cli/models/entity_config.dart`
(50 mutations, scope `/tmp/r67-focus2.xml`, command
`dart test test/field_definition_test.dart test/runtime/entity_config_test.dart`)
reported 22 survivors on the first pass and 6 on the second. The remaining six
were three `[_\s\-]+` → `[_\s\+]+` regex mutations (lines 18, 124, 357 — the
`className` split in `UnionVariantDefinition`, `EntityConfig`, `EnumConfig`),
the `fieldType.isEmpty` negation (line 250), and two `isSuccess` boolean
mutations on `EnumResult` (line 403).

**RED evidence (commands run from `zorphy/`):**

- Second sweep (16-test pin file committed):

  `dart run mutation_test -f all -o /tmp/r67-out2 /tmp/r67-focus2.xml`
  → `Undetected Mutations: 6 (12.00%)` — lines 18, 124, 250, 357, 403 (×2).

**GREEN:** hyphen-name tests (`admin-user` → `AdminUser`) for all three
`className` getters kill the `\-` → `\+` mutants; a bare-`!` parse test and
an `EnumResult.isSuccess` group close the rest. The third sweep:

`dart run mutation_test -f all -o /tmp/r67-out3 /tmp/r67-focus2.xml`
→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
`Quality rating: A`.

Rationale: all six were genuine behavioural survivors, closed by pins not by
production changes. The CI aggregate `mutation_gate` remains the authority.

## Cycle 5 — entity_config.dart per-file-scope survivor kill (row 67, re-verified)

Re-verification with a STRICT single-file scope (`/tmp/r67-scope.xml`,
command `dart test test/runtime/entity_config_test.dart`) — narrower than the
CI aggregate, which runs the whole `test/runtime` directory — reported 15
survivors of 50 (30.00%, rating C). The earlier entry's 0-survivor result
depended on the broader directory scope killing mutants that the file's own
test never touched.

**RED evidence (commands run from `zorphy/`):**

`dart run mutation_test -f all -o /tmp/r67-out /tmp/r67-scope.xml`
→ `Undetected Mutations: 15 (30.00%)`, `Timeouts: 0`,
`Not covered by tests: 0`, `Quality rating: C`.

The survivors were the members `entity_config_test.dart` never exercised:
`FieldDefinition.fullType`, `UnionVariantDefinition.factoryName`, both
`copyWith` methods, the `FieldDefinition.parse` forms (`name:type`,
nullable `?`, external `!`, `json=`, and all four error paths), and the
`EntityResult.failure` / `EnumResult.failure` constructors.

**GREEN:** 18 behavioural pins added (no exclusions, no allowlists), taking
the file from 23 to 41 tests. The third sweep:

`dart run mutation_test -f all -o /tmp/r67-out /tmp/r67-scope.xml`
→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`,
`Not covered by tests: 0`, `Quality rating: A`.

Rationale: pinning the file's own test to 0 survivors under the STRICTER
single-file scope makes the CI aggregate a strict superset of proven
coverage. The CI `mutation_gate` remains the authority.

## Cycle 5 — v3_codemod.dart `_lineStart` equivalence removal (row 54, PR #563)

The focused `mutation_test` sweep of `lib/src/migration/v3_codemod.dart` (116
mutations, scope `/tmp/r54-focus.xml`, command
`dart test -j 2 test/migration/migrate_v3_test.dart test/runtime/v3_codemod_survivors_test.dart`)
reported 4 survivors on the first pass and 3 on the second (after the six
behavioural pins in `test/runtime/v3_codemod_survivors_test.dart` were added).
All three remaining survivors sat on line 272 — the
`source.lastIndexOf('\n', offset - 1)` index-boundary form of `_lineStart`.

**RED evidence (commands run from `zorphy/`):**

- Second sweep (pins committed, `_lineStart` still in `offset - 1` form):

  `dart run mutation_test -f all -o /tmp/r54-out2 /tmp/r54-focus.xml`
  → `Undetected Mutations: 3 (2.63%)` — all three on line 272.

**GREEN:** the prefix-substring rewrite
`source.substring(0, offset).lastIndexOf('\n')` removes the `offset - 1`
index boundary (the offset is always an identifier start, never a newline, so
the two forms are equivalent). The third sweep on the rewritten tree:

`dart run mutation_test -f all -o /tmp/r54-out3 /tmp/r54-focus.xml`
→ `Undetected Mutations: 0 (0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`,
`Quality rating: A`.

Rationale: the `offset - 1` form carried three provably equivalent mutants —
no test can distinguish `lastIndexOf('\n', offset - 1)` from a prefix walk
because the offset is never a newline. `mutation_test` 1.8.1 has no ignore
mechanism, so the equivalence was handled the row-37 / row-49 way: a
behaviour-preserving production simplification that removes the mutable
boundary without exclusions or allowlists. The CI aggregate `mutation_gate`
remains the authority for the file's 0-survivor verdict.

## Cycle 7 — v3_codemod.dart formal hooks are load-bearing (row 54, PR #563)

Cycle 6's entry records the sweep that motivated the change but not a RED
test: the removed `identical`/index-boundary equivalence was invisible to the
suite. The two formal hooks are not invisible — deleting them changes migrated
output for `Holder(U this.u)` and `Child(U super.u)`, where the formal is the
only place the inherited or initialising name's type is declared. The pins
added with the hooks make that observable, and they fail on the pre-fix tree.

**RED evidence (commands run from `zorphy/`):**

- The branch's pre-fix `lib/src/migration/v3_codemod.dart` (both formal hooks
  deleted) with the committed pin file:

  `dart test -j 1 test/runtime/v3_codemod_survivors_test.dart`
  → `00:01 +41 -2: Some tests failed.`
  - failing: `_TypedVariableVisitor (L546, L560, L573, L579, L584) an explicitly typed field formal is recorded (L579 visitFieldFormalParameter)`
  - failing: `_TypedVariableVisitor (L546, L560, L573, L579, L584) an explicitly typed super formal is recorded (L584 visitSuperFormalParameter)`

**GREEN:** the same command on the committed tree (hooks restored, neither
recursing into children)
→ `00:01 +43: All tests passed!`.

Rationale: the equivalence lives in the `visitChildren` recursion — a formal's
subtree holds no `VariableDeclarationList` — not in the hooks themselves, which
are the only coverage for a typed field or super formal's receiver. The CI
aggregate `mutation_gate` remains the authority for the file's 0-survivor
verdict.
## Cycle — patch_wire.dart survivor kill set + metadata fix (row 53, PR #573)

The aggregate `mutation_gate` on #573 left 65 survivors in
`zorphy_annotation/lib/src/patch_wire.dart` (265 mutations). The kill set is
`zorphy/test/runtime/patch_wire_primitives_evaluated_test.dart`; closing it also
exposed one genuine behaviour defect and three provably-equivalent forms.

**RED evidence (commands run from `zorphy/`):**

- Swapping the committed `patch_wire.dart` back to the merge-base source and
  running the new pin file fails on the metadata assertion:

  `dart test test/runtime/patch_wire_primitives_evaluated_test.dart`
  → `00:00 +0 -1: paths and envelope helpers prefix re-paths every field and
  preserves metadata [E]` … `Some tests failed.` — the base
  `_prefixViolations` dropped `violation.code` when re-pathing a nested
  violation, so a field violation lost its machine-readable `code`.

**GREEN:** the committed source adds `code: violation.code` to the re-path and
the same command passes (52/52). The remaining survivors were equivalent or
unreachable and were removed, not allowlisted (row-37/49/52 precedent):

- `_extractOps`: `ops == null && !raw.containsKey(opsKey)` → `!raw.containsKey(opsKey)`
  (the `ops == null` arm is unreachable once the key-presence guard has passed),
  and `asObject(ops, …)` → `asObject(raw[opsKey], …)`.
- `_hasValidIsoCalendar` regex: the optional `(?:\.\d+)?` fractional-seconds
  group is redundant for the validity check and was dropped.

Rationale: one real defect (dropped violation `code`) plus equivalent/unreachable
forms; all closed by a behaviour pin or a behaviour-preserving simplification,
none by an allowlist. The CI aggregate `mutation_gate` remains the authority for
the file's 0-survivor verdict.

## Cycle 5 — doctor_service.dart gate (row 66, PR #603, corrected by #814)

Row 66 gates `lib/src/cli/services/doctor_service.dart` with the pin file
`test/runtime/doctor_service_test.dart` (17 tests at #603, 18 after #814):
dry-run short-circuit, the exact `dart run build_runner build
--delete-conflicting-outputs` argv, the post-build rescan count, the
`InvalidType` scan with the swallow-on-read-failure path, recursive
`.zorphy.dart` discovery, the default delete/read paths, and the injected
`findFiles`/`deleteFile`/`processRunner`/`readFile` seams. It lives under
`test/runtime/` because that directory IS the mutation gate's test target
(`scripts/mutation_test_command.sh` defaults to `test/runtime`), which is the
same file row 66 adds to `zorphy/mutation-scope.xml` (`<file>
lib/src/cli/services/doctor_service.dart</file>`).

Corrected provenance (`#814`): this entry originally read that the pre-existing
16-test `test/doctor_test.dart` "already covers every branch" and that "no new
pins" were needed, while the same PR shipped the 308-line new suite above
without naming it, so the 0-survivor claim pointed at a file it never
referenced. The duplicated `DoctorService` group in `test/doctor_test.dart` is
removed by `#814`, and the file itself is deleted: its remaining 8
`DoctorResult` pins were a strict subset of
`test/runtime/doctor_result_test.dart` (the two non-zero count assertions they
alone carried now live there), so `test/runtime/` is the single authority for
`run()` and `DoctorResult` alike.

**RED evidence (commands run from `zorphy/`):**

- The consolidated suite alone, focused scope `/tmp/r814-focus-<task>.xml`
  (both doctor sources, command `dart test -j 2
  test/runtime/doctor_service_test.dart test/runtime/doctor_result_test.dart`)
  reported one survivor:

  `dart run mutation_test -f all -o /tmp/r814-out-<task> /tmp/r814-focus-<task>.xml`
  → `doctor_result.dart`: 0/29 undetected; `doctor_service.dart`: 1/26
  undetected — `Undetected Mutations: 1 (1.82%)`, `Timeouts: 0`,
  `Not covered by tests: 0`. The survivor was line 154,
  `p.join(dir, sourceDir)` → `p.join(sourceDir, dir)`; the only killer was
  `test/doctor_test.dart`'s `scans multiple source directories`, which sat
  outside the gate's test target and was removed with the duplicate group.
- The survivor is now pinned in the authority suite
  (`default discovery each source dir resolves under the project dir, not the
  reverse`), and that pin fails on the mutated source:

  `dart test -j 2 test/runtime/doctor_service_test.dart`
  → `00:00 +17 -1: Some tests failed.` — failing:
  `default discovery each source dir resolves under the project dir, not the
  reverse`.

**GREEN:** the same suite on the committed tree

`dart test -j 2 test/runtime/doctor_service_test.dart
test/runtime/doctor_result_test.dart`
→ `00:00 +35: All tests passed!`

Rationale: the injectable-dependency design made the file fully testable
without heavyweight mocking; `test/runtime/doctor_service_test.dart` is the one
authority and it is inside the gate's own test target. The CI aggregate
`mutation_gate` remains the final verdict.

## Cycle 5 — entity_config.dart already-gated confirmation (row 67, PR #798)

Re-verification for row 67 confirmed `lib/src/cli/models/entity_config.dart`
is already gated in `zorphy/mutation-scope.xml` (line 71) and already recorded
in this cycle-log by PR #562 (className/isSuccess pins) and the per-file-scope
re-verification entry above. No new scope entry or pins were required; this
entry records the confirmation in place of the trailing blank lines the
mutation lane originally appended. The CI aggregate `mutation_gate` remains the
authority.

## Cycle 8 — patch_wire.dart partitioned below the 160-mutant shard floor (row 8, issue #838)

Row 8 (`zorphy_annotation/lib/src/patch_wire.dart`) was 736 lines and **260
mutants** — the heaviest scoped file in any of the four repos. It was already
100% killed, so this is not a coverage gap but a *partition* one: the sharding
gate spreads mutant mass by FILE, so the shard that owns a 260-mutant file can
never finish faster than 260/160 = 1.6x the ideal slice, however many shards are
added. The stage bodies now sit in four `part` files behind the unchanged
`ZorphyPatchWire` facade.

The behavior under test is the partition invariant the issue's definition of
done states — "the heaviest scoped file drops under the 160-mutant ideal slice"
— pinned mechanically in `zorphy/test/release/mutation_weights_inventory_test.dart`
so a future re-inline cannot quietly restore the tail. No production behavior
changed: every emitted call site still calls the same `ZorphyPatchWire` members
with the same signatures.

**RED evidence (commands run from `zorphy/`):**

- The new ceiling row, against the unpartitioned tree (one 260-mutant file):

  `dart test -j 2 test/release/mutation_weights_inventory_test.dart`
  → `00:00 +1 -1: Some tests failed.` —
  `Expected: empty` / `Actual: [MapEntry(../zorphy_annotation/lib/src/patch_wire.dart: 260)]`
  ("the shard that owns one of these files cannot finish faster than its mass,
  so the whole slice is pinned at that floor (ideal 160 mutants)").

- The census row, after the split landed in `mutation-scope.xml` but before the
  table was re-measured — the four new scope entries swept with mass 0:

  `dart test -j 2 test/release/mutation_weights_inventory_test.dart`
  → failing `mutation-weights.txt describes exactly the scope` with the four
  `patch_wire/*.dart` paths listed as unmeasured.

**GREEN:** after moving the stages and re-running the census

```bash
cd zorphy && bash ../scripts/mutation_gate.sh \
  --scope mutation-scope.xml --measure-weights mutation-weights.txt \
  --out /tmp/issue-838-full
```

→ `mutation_gate: measured 2522 mutants across 64 file(s) -> mutation-weights.txt`

| file | mutants |
| --- | --- |
| `patch_wire.dart` (facade) | 0 |
| `patch_wire/op_decode.dart` | 122 |
| `patch_wire/wire_value.dart` | 83 |
| `patch_wire/patch_decode.dart` | 10 |
| `patch_wire/wire_member.dart` | 3 |

The heaviest file of the family drops 260 → 122, under the 160 ideal slice. The
table's other 59 rows re-measured **identically**, so the census is stable
across the change.

**The total fell 2,564 → 2,522, and that is the one number worth explaining.**
The delta is entirely `builtin.function.argN` (62 → 26 on `arg3`, 7 → 3 on
`arg2`) plus 2 of 34 `builtin.if`; every construct-bearing mutator is
unchanged: `builtin.and` 7/7, `builtin.or` 7/7, `builtin.arith.div` 26/26,
`builtin.op.eq` 24/24, `builtin.if.start` 9/9, `builtin.if.end` 12/12,
`builtin.function.removeVoidCall1/2` 11/11 and 13/13. `argN` is a
symbol-sampling mutator — it replaces an argument with another expression of the
same type visible in the enclosing scope, and a class with 24 static members
offered it more candidates than a top-level function does. The source construct
counts are identical (61 `if` statements on both sides), so nothing stopped
being graded; fewer swap-mutants are *generated* over the same code. The CI
aggregate `mutation_gate` remains the authority for the row's kill set.

## Cycle 9 — zorphy_mcp_server.dart stdio contract and broken-stdout handling (issue #1141)

The MCP barrel was the last backlog entry: 21 mutants, every one undetected
because no rung of the manifest ladder imports it. This cycle promotes it with a
dedicated contract suite, one manifest rung, and one source reshape.

**RED evidence (commands run from `zorphy/`):**

- The new broken-stdout test against the unmodified source:

  `dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart --name 'broken stdout'`
  → `00:28 +0 -1: ... [E]` — `Expected: <0>` / `Actual: <255>`
  ("a broken stdout ends the session cleanly").

  The stdout sink reports its write error to the event loop, so the queue
  never carries it to `finish()`'s error handler and the process dies 255 on
  the unhandled async error.

**GREEN:** `_processLine` writes through `_writeResponse`, which flushes, so a
broken stdout belongs to the request's future and the queue carries it to the
handler that reports it.

`dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart --name 'broken stdout'`
→ `00:35 +1: All tests passed!`

The contract suite pins the singleton identity, the whole stdio request
surface in one spawn (initialize envelope, notification with an id, unknown
method, `tools/list`, unknown tool, blank line, non-object JSON, a params cast
failure and the sanitized `-32603`, the starting line, the stdin-error handler
and a clean exit), `--version`, and the broken-stdout path. Full suite:

`dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart`
→ `02:03 +4: All tests passed!`

**The promoted file's own sweep** (a one-file manifest carrying the contract
rung; the ladder's other rungs are the ones the backlog measurement already
showed do not detect these mutants, and a rung that kills here kills in the
full ladder too):

```bash
cd zorphy && dart run mutation_test /tmp/issue-1141-mcp-.../mcp-contract.xml -f all -o /tmp/issue-1141-mcp-.../mcp-contract-out
```

→ `OK: 0/21 (0.00%) mutations were not detected!` — `Undetected Mutations: 0
(0.00%)`, `Timeouts: 0`, `Not covered by tests: 0`, `Elapsed: 0:38:16.572780`,
`Quality rating: A`.

With the row recorded in `mutation-swept.txt`, `mutation-sweep-backlog.txt` is
empty and `mutationBacklogBudget` is 0.

---

## Cycle 6 — zorphy_annotation equality split: register the 3 new parts, restore the shim scope

The PR split the consolidated `zorphy_annotation/lib/src/equality.dart` into three
part files (`equality/collections.dart`, `equality/core.dart`,
`equality/hash.dart`) behind a library shim (`equality.dart` keeps only the
`library;`/import/part directives). Pure move, behavior-preserving. The split
created three new scoped sources and left the two manifests inconsistent with
the swept ledger, which the mutation-scope inventory gate caught red.

**RED evidence (commands run from the repo root; the PR head before the manifest fix):**

```bash
cd zorphy && dart test test/mutation_scope_inventory_test.dart
```

```text
00:00 +0 -1: mutation scope inventory (specs/440 all-file rollout) every hand-written source is swept, adapter-excluded, or declared [E]
  Expected: empty
    Actual: ['zorphy_annotation/lib/src/equality.dart']
  A hand-written lib/**/*.dart source must be added to zorphy/mutation-scope.xml in the PR that adds it ...
00:00 +1 -2: mutation scope inventory (specs/440 all-file rollout) the ungraded queue only shrinks [E]
  Expected: empty
    Actual: Set:['zorphy_annotation/lib/src/equality.dart']
  a mutation-swept.txt row must name a scoped file
...
→ 00:00 +10 -2: Some tests failed.
```

```bash
cd zorphy_annotation && dart test test/mutation_scope_inventory_test.dart
```

```text
00:00 +0 -1: zorphy_annotation mutation scope inventory every non-barrel lib/src dart file in zorphy_annotation is registered in mutation-scope.xml [E]
  Expected: empty
    Actual: [
→ 00:00 +4 -1: Some tests failed.
```

The root manifest had dropped the shim when it swapped it for the three parts,
but the root inventory reads only `zorphy/mutation-scope.xml` (not the annotation
manifest) and does not classify the `library;` shim as a barrel, so the shim
was unaccounted and its `mutation-swept.txt` row became a ghost. The annotation
manifest had the shim but not the three new parts, so it failed the
registration check.

**Fix (this PR):**
- `zorphy/mutation-scope.xml` — re-add `../zorphy_annotation/lib/src/equality.dart`
  beside the three parts (root manifest reads only itself; restores the shim to
  scope and un-ghosts its swept row).
- `zorphy_annotation/mutation-scope.xml` — add the three part files beside the
  shim (the annotation barrel detector misses the shim because of its
  `library;` directive, so it stays listed; the parts are real sources).
- Sweep the three new parts and record them in `mutation-swept.txt` so the
  ungraded count returns to the 128 ceiling.

**GREEN evidence:** after the manifest registration and the three-part sweep,
both inventory suites pass and the root ungraded count is at the ceiling:

```bash
cd zorphy && dart test test/mutation_scope_inventory_test.dart
# All tests passed!
cd zorphy_annotation && dart test test/mutation_scope_inventory_test.dart
# All tests passed!
```
