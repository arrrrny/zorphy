# TDD Cycle Log — Issue #1190 (acceptance follow-up for PR #1188)

Append-only evidence. The chore is "the deferred acceptance run, actually run":
the merge of `#1188` (826cf36c) landed before `dart analyze --fatal-infos`,
the `api_summary` surface checks, the full `dart test -j 2` suite and the
mutation gate had produced a verdict.

## Cycle 1 — RED: the full suite is red at the merge commit

**RED evidence (commands run, output excerpted).** `cd zorphy && dart test -j 2`
on 826cf36c → `00:12 +89 -2: test/release/module_size_test.dart: every module of the nine monoliths is <= 350 LOC [E]`
(five failures):

- `test/release/dependency_constraints_unchanged_test.dart` [E] —
  `Which: at location ['zuraffa_mutation_gate'] is '^0.14.0' instead of '^0.12.0'`
- `test/release/module_size_test.dart` [E] —
  `zorphy/lib/src/emission/polymorphic_patch_emitter/wire_stage_encode.dart: 405`
- `test/release/mutation_weights_inventory_test.dart` [E] — scoped files with no
  measured mass: `../zorphy_annotation/lib/src/wire_codec_table.dart`,
  `lib/src/emission/wire_codec_table_emitter.dart`
- `test/release/tdd_backfill_completeness_test.dart` [E] — specs without
  `tdd/test-list.md`: `1187-wire-codec-tables`,
  `1182-patch-wire-type-outside-hierarchy`
- `test/release/mutation_scope_guard_test.dart` [E] — `test/runtime/ has zero
  process-spawning files`: `Actual: <1>`, `zorphy/test/runtime/wire_codec_table_evaluated_test.dart`

## Cycle 2 — the dependency pin record follows the declared constraint

**RED evidence:** cycle 1's `dependency_constraints_unchanged_test.dart`
failure. `17b3fa1f` moved the dev pin to `^0.14.0` (the gate now owns the
ratchet) but the record still said `^0.12.0`.

**GREEN step.** The expected map names `^0.14.0`, with the reason.

**GREEN evidence.** `cd zorphy && dart test -j 2 test/release/dependency_constraints_unchanged_test.dart`
→ `00:00 +1: All tests passed!` (in the 6-test batch below).

## Cycle 3 — the spawned wire-codec round trip leaves the fast mutation scope

**RED evidence:** cycle 1's `mutation_scope_guard_test.dart` failure (one
process-spawning file in `test/runtime/`).

**Test-first step.** The proof-layer twin
`zorphy/test/emission/wire_codec_table_runtime_test.dart` owns the spawned
`dart run` round trip; the in-process half keeps only the in-process compose
assertions and declares `@Tags(['analyzer'])`. The tag does not put a file in
the sweep: the manifest runs only `test/runtime`, and the merge with master
moved the in-process half to `test/emission/`, so the guard's
`_analyzerBackedScopeFiles` does not carry it. A shared fixture root was the
first GREEN attempt's failure (`+0 -1` when both files ran under `-j 2`): each
file now owns its own temp root.

**GREEN evidence.**

- `dart test -j 2 test/emission/wire_codec_table_evaluated_test.dart test/emission/wire_codec_table_runtime_test.dart`
  → `00:09 +2: All tests passed!`
- `dart test -j 2 test/release/mutation_scope_guard_test.dart --name 'zero process-spawning'`
  → `00:00 +1: All tests passed!`
- `--name 'structurally bounded'` → `00:00 +1: All tests passed!`

## Cycle 4 — the patch emitter modules are back under the 350 LOC ceiling

**RED evidence:** cycle 1's `module_size_test.dart` failure
(`wire_stage_encode.dart: 405`).

**GREEN step.** Moved `_readValue` to `wire_stage.dart` and `_encodeKey` /
`_readKeyValue` to `method_helpers.dart`; no behavior change, same file count
(so no new scope or pairing entry).

**GREEN evidence.**

- `wc -l` → `wire_stage_encode.dart 246`, `wire_stage.dart 342`,
  `method_helpers.dart 145` (all <= 350).
- `dart analyze lib/src/emission/polymorphic_patch_emitter/` → `No issues found!`
- `dart test -j 2 test/release/module_size_test.dart test/emission/polymorphic_patch_emitter_test.dart`
  → `00:01 +14: All tests passed!`

## Cycle 5 — the two unmeasured scoped files get their measured mass

**RED evidence:** cycle 1's `mutation_weights_inventory_test.dart` failure.

**Measurement (command run).** The gate's dry census (no test command runs, no
mutated source is written):
`cd zorphy && dart run zuraffa_mutation_gate:zmutation_gate --measure-weights /var/tmp/weights-1190.txt --out /var/tmp/census-1190 --config mutation-scope.xml --allow-dirty`
→ `mutation_gate: measured 5974 mutants across 204 file(s)`, with
`../zorphy_annotation/lib/src/wire_codec_table.dart 7` and
`lib/src/emission/wire_codec_table_emitter.dart 3`.

**GREEN step.** Both rows added to `mutation-weights.txt` in sorted position.

**GREEN evidence.** `dart test -j 2 test/release/mutation_weights_inventory_test.dart`
→ `00:00 +3: All tests passed!`

## Cycle 6 — TDD test-list backfill (paperwork)

**RED evidence:** cycle 1's `tdd_backfill_completeness_test.dart` failure.

**GREEN step.** Wrote `specs/1182-.../tdd/test-list.md` and
`specs/1187-.../tdd/test-list.md` from each cycle log's recorded cycles, one row
per behavior, each naming the test file that asserts it.

**GREEN evidence.** `dart test -j 2 test/release/tdd_backfill_completeness_test.dart`
→ `00:00 +1: All tests passed!` (in the 6-test batch below).

Combined batch: `dart test -j 2 test/release/dependency_constraints_unchanged_test.dart test/release/tdd_backfill_completeness_test.dart test/release/module_size_test.dart`
→ `00:00 +6: All tests passed!`

## Cycle 7 — the two analyzer-heavy suites get explicit timeouts

**RED evidence (commands run, output excerpted).** The full suite's second run
recorded two 30 s timeouts (both analyzer-backed files under host load):

- `cd zorphy && dart test -j 2` → `09:19 +871 -1: test/api/api_summary_golden_test.dart: regeneration is a no-op on a clean tree (byte-identical) [E]`
  → `TimeoutException after 0:00:30.000000`
- `cd zorphy && dart test -j 2` → `20:05 +1132 -2: test/emission/issue_1152_object_field_unnecessary_cast_test.dart: Object? field casts (#1152) a widened Object? field is never written through `as Object?` [E]`
  → `TimeoutException after 0:00:30.000000`

Both are host load, not a verdict (Hard Rule 4): `api_summary_golden_test` runs
two full `apiSummary` resolutions, and `issue_1152` resolves real IR.

**GREEN step.** Both files declare `@Timeout(Duration(minutes: 3))` on
`library;` — the same headroom `wire_codec_table_emitter_test` took in #1187
cycle 7. No assertion changed.

**GREEN evidence (under the same host load).**

- `cd zorphy && dart test -j 2 test/api/api_summary_golden_test.dart` → `01:48 +3: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/issue_1152_object_field_unnecessary_cast_test.dart` → `00:31 +2: All tests passed!`

