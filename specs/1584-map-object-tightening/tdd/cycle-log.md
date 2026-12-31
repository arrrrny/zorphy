# Cycle Log — Issue #1584 (tighten `Map<String, dynamic>` → `Map<String, Object?>`)

Append-only evidence for the `feat/issue-1584` change. This is a
**behavior-preserving type tightening**: internal (and the two named public
facade) loose `Map<String, dynamic>` / bare-`dynamic` signatures become
`Map<String, Object?>` / `Object?`. Because a stricter type can never make a
previously-passing behavior test fail-before/pass-after, there is no
behavioral red→green for this change; the acceptance criterion (the static
type) is asserted against the real sources, and the existing paired suites are
the negative controls (green on both sides). Recorded 2026-12-30.

## Scope

7 files, all non-baselined with existing mirrored tests (no pairing change):

- `zorphy_annotation/lib/src/query/sort.dart:19` — `Sort.toJson()` → `Map<String, Object?>` (public facade; api.txt regen).
- `zorphy/lib/json_to_entity.dart:18` — `JsonToEntity.parse(Map<String, dynamic>)` → `Map<String, Object?>` (public facade; stale issue path `src/json_to_entity.dart` resolved to the live root facade; api.txt regen).
- `zorphy/lib/src/json_to_entity/engine.dart` — 5 `Map<String, dynamic>` + 2 bare `dynamic` params → `Object?` (the facade's engine).
- `zorphy/lib/src/json_to_entity/from_json_pipeline.dart:51` — `required dynamic sample` → `Object?`.
- `zorphy/lib/src/cli/commands/update_commands.dart:49` — local `<String, dynamic>` → `<String, Object?>`.
- `zorphy/lib/src/cli/services/import_resolver.dart:74,77` — `Map<String, dynamic>?` config + `.cast<String, dynamic>()` → `Object?`.
- `zorphy/lib/src/cli/services/project_validator/checks_pubspec.dart:34-35,51,54,130` — 5 `Map<String, dynamic>` → `Object?` (stale issue path `services/checks_pubspec.dart` resolved to the live `project_validator/`).

**Excluded (named reason — not in the issue's Affected Files / Root Cause "concentrated in" list, and/or repo-gated):**
- `zorphy/lib/src/cli/models/doctor_result.dart:119` — `DoctorResult.toJson` is **public** API (api.txt), not an *internal* occurrence (acceptance 1), and the file is baselined-unpaired (rule 9 backfill = separate chore).
- `zorphy/lib/src/cli/services/version_checker.dart:68,135` — `:135` is a **public** `checkForUpdateSync` signature (api.txt), not internal; not named in the issue.
- `zorphy/lib/src/cli/services/version_checker_internal.dart` — **baselined-unpaired** (rule 9 backfill = separate chore); not named.

Remaining loose dynamics in the excluded baselined/public files are outside this chore's named scope and its internal/public split.

## Cycle 1 — RED: criterion test fails against the unfixed tree

**Test-first step.** `zorphy/test/map_object_tightening_test.dart` was written and
committed BEFORE any `lib/` edit. It reads the REAL tightened sources (never a
stub/fake), strips comments/string literals (so the `'dynamic'` element of
engine.dart's `_dartKeywords` set and the generated `'List<dynamic>'` type string
are not mistaken for types), and asserts every tightened file carries **zero**
loose `dynamic` type annotations.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/map_object_tightening_test.dart`
  → `00:00 +0 -7: Some tests failed.`
  - all 7 files reported as still carrying a loose `Map<String, dynamic>/dynamic`
    type, e.g.:
    - `zorphy/lib/json_to_entity.dart ... still carries a loose Map<String, dynamic>/dynamic type`
    - `zorphy/lib/src/json_to_entity/engine.dart ...`
    - `zorphy/lib/src/json_to_entity/from_json_pipeline.dart ...`
    - `zorphy/lib/src/cli/commands/update_commands.dart ...`
    - `zorphy/lib/src/cli/services/import_resolver.dart ...`
    - `zorphy/lib/src/cli/services/project_validator/checks_pubspec.dart ...`
    - `zorphy_annotation/lib/src/query/sort.dart ...`

## GREEN step

Implemented the smallest change that removes every loose `dynamic` type in the 7
files (`Map<String, dynamic>`→`Map<String, Object?>`, bare `dynamic`→`Object?`),
regenerated `zorphy/api.txt` and `zorphy_annotation/api.txt` via
`tool/api_summary_regenerate.sh` (public facades `Sort.toJson` /
`JsonToEntity.parse`), and added this cycle-log.

**GREEN evidence (commands run, outputs excerpted):**
- `cd zorphy && dart test -j 2 test/map_object_tightening_test.dart` → `00:00 +7: All tests passed!` (7/7 files clean)
- negative controls (existing paired suites, green before AND after — no behavior change):
  - `dart test -j 2 test/json_to_entity_test.dart test/cli/json_to_entity_parity_test.dart` → `00:38 +19: All tests passed!`
  - `dart test -j 2 test/cli/commands/update_commands_test.dart test/cli/services/import_resolver_test.dart test/cli/services/project_validator/checks_pubspec_test.dart` → `00:01 +29: All tests passed!`
  - `dart test -j 2 test/runtime/import_resolver_test.dart test/runtime/query_sort_evaluated_test.dart` → `00:00 +30: All tests passed!`
  - `dart test -j 2 test/json_to_entity/engine_test.dart test/json_to_entity/from_json_pipeline_test.dart` → `00:00 +19: All tests passed!`
  - `cd zorphy_annotation && dart test -j 2 test/query/sort_test.dart` → `00:00 +4: All tests passed!`
- `dart analyze --fatal-infos` on all 6 changed zorphy files + `sort.dart` → `No issues found!`
- `dart format --output=none --set-exit-if-changed <the 7 files>` → `Formatted 7 files (0 changed)`
- package-wide `cd zorphy && dart analyze --fatal-infos lib/` → 1 issue, the SAME pre-existing
  `src/parser/hierarchy_resolver.dart:344` info present at base (untouched by this change;
  my files add zero new diagnostics). zorphy_annotation / zorphy_migrator were clean at base.

## Disclosure

- Sliced: ran the criterion test + the paired suites for every touched area + analyze on the changed files + format; full suite deferred to the merge gate (forklift#1184).
- Pre-existing analyze reds in untouched files (`test/audit/_golden_matrix_probe.dart`, `example/`, one `lib/src/parser/hierarchy_resolver.dart` info) are not caused by this chore and are not fixed (brief: do not fix unrelated code); they are reported, not hidden.
- Public signature widening (`Sort.toJson` return, `JsonToEntity.parse` param) is source-compatible (mutual assignability) and is regenerated in both api.txt; documented for reviewers.
