# TDD Cycle Log — Issue #1290 (acceptance follow-up for PR #1287)

Append-only evidence. The chore is "the deferred acceptance run, actually run":
the merge of `#1287` landed while the `#1272` acceptance item
`dart analyze --fatal-infos` and `dart test -j 2` green was still open, because
the full suite was not green on the shared host.

## Cycle 1 — RED: the full suite is red on master

**RED evidence (commands run, output excerpted).**

- `cd zorphy && dart test -j 2 test/api/api_summary_golden_test.dart`
  → `+2 -1: Some tests failed.` with
  `api.txt does not match the public API this tree generates.`
  `@@ line 639 @@`
  `-    paths (getter: List<String>?)`
  `+    nestedPaths (getter: List<String>?)`
- `cd zorphy && dart test -j 2 test/audit/class_name_convention_test.dart test/audit/deterministic_structural_guards_test.dart test/audit/no_bare_catch_audit_test.dart test/audit/source_emitter_stringbuffer_audit_test.dart test/audit/v3_golden_matrix_and_structural_guards_test.dart`
  → `+41 -1:` `lib/src/emission/entity_descriptor_generator/indexes_class.dart assembles Dart source with StringBuffer (lines 205); the v3 rule is 100% package:code_builder emission`
  (`Expected: empty` / `Actual: [205]`).
  The same slice also recorded `deterministic_structural_guards_test.dart`:
  `build_runner generation failed (exit -1); the structural probe measures generated code and cannot run without it: compiling builders/aot`
  — generation timed out under host load, an environmental verdict, not a code one.
- `cd zorphy && dart test -j 2 test/archetypes/archetypes_test.dart test/archetypes/decorator_edge_cases_test.dart test/archetypes/query_decorators_test.dart test/archetypes/zorphy_mock_edge_cases_test.dart`
  → `+53 -2: Some tests failed.`, both
  `TimeoutException after 0:00:30.000000: Test timed out after 30 seconds.`
  in `decorator_edge_cases_test.dart` (host load, re-checked below).

## Cycle 2 — GREEN: the api golden follows the #1291 rename

**RED evidence:** cycle 1's `api_summary_golden_test.dart` failure.
`#1291` renamed `ZorphyIndex.paths` to `nestedPaths` and updated
`zorphy_annotation/api.txt`, but `zorphy/api.txt` still carried the old getter.

**GREEN step.** `cd zorphy && ./tool/api_summary_regenerate.sh` rewrote the one
stale line; `git diff` is exactly
`-    paths (getter: List<String>?)` / `+    nestedPaths (getter: List<String>?)`.

**GREEN evidence.**
`cd zorphy && dart test -j 2 test/api/api_summary_golden_test.dart test/api/public_surface_test.dart`
→ `+4: All tests passed!`

## Cycle 3 — GREEN: the nested accessor is code_builder emission

**RED evidence:** cycle 1's `source_emitter_stringbuffer_audit_test.dart`
failure at `indexes_class.dart:205`. `_nestedAccessor` (added by `#1275`)
assembled the getter chain with a `StringBuffer`, against Non-Negotiable Rule 1.

**GREEN step.** `_nestedAccessor` now builds the chain as a code_builder
`Expression` (`refer('entity').property(...)`, then `nullSafeProperty` /
`property` per hop) and renders it through `DartEmitter` once, the same seam
`mock_fixture_emitter/seed_helpers.dart` already uses. The `?.`-on-nullable
behaviour is unchanged and asserted by the existing pair.

**GREEN evidence.**
`cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator/indexes_class_test.dart test/audit/source_emitter_stringbuffer_audit_test.dart`
→ `+113: All tests passed!`

## Cycle 4 — the full-suite verdict: host-bound, not green

**Command (the acceptance command).** `cd zorphy && dart test -j 2`, one run
started at `2026-12-23T12:56:57Z`. (The repo's ~6-file slicing rule exists for
the agent harness's 600 s step cap, which a detached run does not have, and
this is the exact command the acceptance item names.)

**Result (stopped by the lane budget, not by the runner).** At
`2026-12-23T14:13:03Z`, after 76 minutes, the run stood at `+445 -13`:
445 passed, 13 failed, and **every** failure was
`TimeoutException after 0:00:30.000000: Test timed out after 30 seconds.`
The host is 2 CPUs at load average 7–8 (another lane's release gate ran
alongside this run), so the remaining ~3,000 tests need hours more than the
opencode lane's 240-minute backstop allows; the run was stopped before the
backstop, not killed by it. No assertion failure was ever reported:

| test file | timeouts |
|---|---:|
| `test/emission/nullable_type_param_lint_test.dart` | 3 |
| `test/emission/intent_emitter_test.dart` | 2 |
| `test/emission/intent_emitter/payload_helpers_test.dart` | 2 |
| `test/emission/boundary_codec_emitter_test.dart` | 2 |
| `test/emission/issue_432_copywith_typed_params_test.dart` | 1 |
| `test/emission/intent_emitter/class_spec_test.dart` | 1 |
| `test/emission/intent_emitter/class_members_test.dart` | 1 |
| `test/emission/intent_emitter/class_members_copy_with_test.dart` | 1 |

`test/archetypes/decorator_edge_cases_test.dart`, which timed out in the
earlier slice run (and again when run alone), passed in this run: the 30 s
per-test timeout is a host-load threshold, not a verdict (AGENTS.md Hard
Rule 4), and it flips between runs. The benchmark cost guards got no verdict
in this run; their own design (#359) treats an overloaded host as
INCONCLUSIVE. The `api` and `audit` slices (including both Cycle 2/3 reds)
passed inside this same full run.

**Analyze half.** `cd zorphy && dart analyze --fatal-infos lib
test/emission/entity_descriptor_generator/indexes_class_test.dart
test/audit/source_emitter_stringbuffer_audit_test.dart` → `No issues found!`
(exit 0). The whole-package form reports 36 errors, ALL in the gitignored
generated `test/audit/_golden_matrix_fixtures.zorphy.dart` pair that CI's
prepare job generates with build_runner; no hand-written source is named.

**Verdict.** The two real reds found on master are fixed and green in their
slices. The acceptance item `dart analyze --fatal-infos` and `dart test -j 2`
green **cannot be certified on this host**: the suite is host-bound, not
code-bound, and hosted CI (the quiet host the issue asks for) was queue-starved
— the master `Dart CI` run was cancelled by the next merge, and the PR's
`CI Gate` stayed `queued` behind 15 runs. Re-run the full suite on a quiet host
or in hosted CI and record it there.
