# 1014 — migrate_v3 subtype warning (v3 emits final class)

## Cycle 1 (#1014) — RED: no subtype warning, then GREEN

**Problem.** v3 emits a generated archetype as a `final class`, so a
v2-legal `class StreamedResponse extends Response` no longer compiles after
`migrate_v3` (`subtype_of_base_or_final_is_not_base_final_or_sealed`), and
the migrator stayed silent about it.

**Reproduction.** A fixture tree with `@Zorphy() abstract class $Response` and
`class StreamedResponse extends Response` ran
`dart run bin/migrate_v3.dart <dir>` → only `would migrate: …/response.dart`
and the dry-run summary; no mention of `StreamedResponse`.

**Test-first step.** `V3Codemod.generatedArchetypeTypesIn` /
`V3Codemod.subtypeWarningsIn` tests were added to
`zorphy/test/migration/v3_codemod_test.dart`, and cross-file warning tests to
`zorphy/test/runtime/migrate_v3_runner_test.dart`, before the detection was
implemented.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/runtime/migrate_v3_runner_test.dart`
  → `00:01 +22 -3: Some tests failed.`
  - `whole-tree knowledge cross-file subtype of a generated archetype warns`
  - `whole-tree knowledge an already-migrated v3 archetype is detected too`
  - `whole-tree knowledge apply warns as well`
- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart`
  → `00:00 +0 -1: Some tests failed.` (`Error: Member not found: 'V3Codemod.subtypeWarningsIn'`)

**GREEN step.** `generatedArchetypeTypesIn` collects generated type names from
v2 AND v3 archetype annotations (so an already-migrated tree is covered);
`subtypeWarningsIn` reports an unannotated class whose extends/with/implements
names one of them (an annotated subtype is a zorphy hierarchy member, not a
warning); the runner prints
`Warning: <file>: <subtype> is a subtype of generated archetype <base> (v3 emits it as a final class)`
without changing the exit code.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/runtime/migrate_v3_runner_test.dart test/migration/v3_codemod_test.dart`
  → `00:02 +41: All tests passed!`
- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart test/runtime/v3_codemod_survivors_test.dart test/cli/mcp_tools_test.dart`
  → `04:45 +101: All tests passed!`
- `dart format lib/src/migration/v3_codemod.dart lib/src/migration/migrate_v3_runner.dart test/migration/v3_codemod_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `Formatted 4 files (1 changed)` (exit 0)
- `dart analyze lib/src/migration/v3_codemod.dart lib/src/migration/migrate_v3_runner.dart test/migration/v3_codemod_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `No issues found!`

## Cycle 2 (#1015 review) — RED: the warning's identity and shape gaps, then GREEN

**Problem.** The review of #1015 found ten threads on the subtype warning: it
matched generated archetypes by bare name tree-wide (an unrelated `Response`
warned), asserted `(v3 emits it as a final class)` for archetypes the emitters
also produce `sealed` / `abstract` / plain, skipped `ClassTypeAlias`, enums and
mixins, did not resolve typedef aliases, read a prefixed annotation as
`z.ZorphyValue` (never matched), classified every `@ZorphyIntent` as final, and
one cross-file runner test asserted neither the exit code nor the file name.

**Test-first step.** New asserting cases were added to
`zorphy/test/migration/v3_codemod_test.dart` (prefixed annotations, class type
alias, enum/mixin, typedef alias with a cycle, `archetypeFactsIn`) and to
`zorphy/test/runtime/migrate_v3_runner_test.dart` (unrelated same-named class,
local shadowing, same-library sealed subtype, intent leaf, intent root across
libraries) before the implementation changed.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `00:01 +25 -6: Some tests failed.`
  - `test/migration/v3_codemod_test.dart: loading` (`Member not found: 'V3Codemod.archetypeFactsIn'`)
  - `whole-tree knowledge an unrelated same-named class does not warn`
  - `whole-tree knowledge a local declaration shadows an imported generated name`
  - `whole-tree knowledge a same-library subtype of a sealed root does not warn`
  - `whole-tree knowledge an intent leaf does not warn`
  - the exact-message assertion on `cross-file subtype of a generated archetype warns`

**GREEN step.** `_hasArchetypeAnnotation` matches the last annotation-name
segment (prefixed annotations); `_superTypeNames` covers classes, class type
aliases, enums and mixins; typedef aliases are resolved with cycle protection;
the message is neutral (`final or sealed`); `archetypeFactsIn` exposes per-file
generated/intent/declared names, annotated supertypes and import/part links,
and the runner scopes the bare names per file (library parts, import/export
reachability, local shadowing, sealed same-library and intent-leaf
suppression).

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `00:01 +55: All tests passed!`
- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart test/runtime/v3_codemod_survivors_test.dart`
  → `00:01 +95: All tests passed!`
- `dart format lib/src/migration/v3_codemod.dart lib/src/migration/migrate_v3_runner.dart test/migration/v3_codemod_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `Formatted 4 files (2 changed)` (exit 0)
- `dart analyze lib/src/migration/v3_codemod.dart lib/src/migration/migrate_v3_runner.dart test/migration/v3_codemod_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `No issues found!`

## Cycle 3 (#1118) — the warning gains a location and a remediation

**RED step.** Added `zorphy/test/migration/migrate_v3_runner_test.dart` (the
mirror pair for `migrate_v3_runner.dart`) asserting the subtype diagnostic
names `streamed.dart:3:1` and both safe remediations instead of a bare
message.

**RED evidence.**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_runner_test.dart test/migration/v3_codemod_test.dart`
  → `00:00 +3 -4: Some tests failed.` (`subtype diagnostics name the file,
  line, column and both safe remediations`, plus the #1069 part-of cases run
  in the same command)

**GREEN step.** `V3Codemod.subtypeDiagnosticsIn` returns structured
`SubtypeDiagnostic`s (offset, line, column, message, remediation);
`subtypeWarningsIn` is its string form, so a caller that only prints is
unchanged. The runner prints
`Warning: <file>:<line>:<column>: <message> (<remediation>)`. No rewrite is
attempted: whether the subtype joins the hierarchy or stops extending the
archetype is the author's decision, and the diagnostic now carries both.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration test/runtime/migrate_v3_runner_test.dart test/release/test_pairing_gate_test.dart test/emission/wire_kind_test.dart test/utils/string_utils_test.dart`
  → `01:49 +218: All tests passed!`
- `cd zorphy && dart analyze lib/src/migration test/migration test/release test/emission test/utils`
  → `No issues found!`
