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
