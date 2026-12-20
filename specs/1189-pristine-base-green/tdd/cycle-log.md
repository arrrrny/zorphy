# Cycle Log — 1189: pristine base green

Append-only evidence. One entry per red-green-refactor cycle.

Base repair for the blocked merge of arrrrny/zorphy#1189: `master` was red
with pre-existing release-gate failures, which blocks every pull request.

---

## Cycle 1 — the module ceiling was breached by the patch wire stage

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `Actual: ['zorphy/lib/src/emission/polymorphic_patch_emitter/wire_stage_encode.dart: 405']`
    (`#1026 decomposes the nine monoliths to <= 350 LOC per file; these grew back`)

**GREEN step.** Moved the two shape-discriminated delta decode bodies out of
`wire_stage_encode.dart` into the existing `method_helpers.dart` part as
`_listDeltaDecode` / `_mapDeltaDecode`. The emitted strings are byte-identical;
the two call sites forward the same arguments. `wire_stage_encode.dart` is now
346 LOC and `method_helpers.dart` 170 LOC, both under the 350 ceiling.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart test/release/dependency_constraints_unchanged_test.dart test/release/tdd_backfill_completeness_test.dart`
  → `00:00 +6: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/wire_codec_table_evaluated_test.dart test/emission/polymorphic_patch_emitter_test.dart`
  → `00:04 +14: All tests passed!`

## Cycle 2 — master red again: MCP part size, bare catch, stale goldens

A second base repair under the same rule. Every failure below was pre-existing
on `origin/master`; none is a behavior change beyond what the repository's own
newer contracts already decided.

**RED evidence.** All lines below are excerpts of one full package run,
`cd zorphy && dart test -j 2`, on `origin/master` (the pool's documented
suite command), plus the matching `zorphy_annotation` run:

- `test/release/module_size_test.dart: every module of the nine monoliths is <= 350 LOC [E]`
  → `00:14 +90 -1: Some tests failed.`
  - `Actual: ['zorphy/lib/src/mcp/zorphy_mcp_server/entity_tools.dart: 417']`
- `test/audit/no_bare_catch_audit_test.dart: no bare catch clause remains in any package lib/ [E]`
  → `21:01 +1325 -5: Some tests failed.`
  - `Actual: ['zorphy/lib/src/cli/runner.dart:81']`
- `test/runtime/intent_digest_evaluated_test.dart: canonical JSON scalars keeps shortest round-trip double forms including signed zero [E]`
  → `00:25 +174 -1: Some tests failed.`
  - `Expected: '{"fields":{"value":-0.0},"intentName":"double"}'`
  - `Actual: '{"fields":{"value":0.0},"intentName":"double"}'`
- `test/cli/mcp_tools_test.dart: create_enum a missing required argument fails with a message [E]`
  → `30:30 +3414 -7: Some tests failed.`
  - `type 'Null' is not a subtype of type 'Map<String, dynamic>' in type cast`
- `test/api/api_summary_golden_test.dart: the committed api.txt is the API this tree generates [E]`
  → `11:03 +852 -4: Some tests failed.`
  - `api.txt does not match the public API this tree generates.` (the tree adds
    `VersionChecker.tryParseVersion`)
- `test/release/tdd_backfill_completeness_test.dart: TDD backfill completeness (issue #392, scope B) every specs/*/ carries a tdd/test-list.md [E]`
  → `00:39 +160 -2: Some tests failed.`
  - `specs/*/ without tdd/test-list.md: 1198-mcp-server-hardening, 1199-analysis-options-lint-baseline`

**GREEN step, per failure.**

- **Module ceiling.** Moved the argument readers and validators
  (`_InvalidParams`, `_requireString`, `_optionalString`, `_optionalBool`,
  `_optionalList`, `_requireStrings`, `_validateFieldMembers`,
  `_fieldDefinitions`, `_variantDefinitions`) from
  `zorphy_mcp_server/entity_tools.dart` into the existing
  `zorphy_mcp_server/tool_dispatch.dart` part (the same library, the shape
  this log's Cycle 1 used for `wire_stage_encode.dart` →
  `method_helpers.dart`). The moved lines are byte-identical (verified as an
  identical line multiset of the diff); `entity_tools.dart` is 276 LOC and
  `tool_dispatch.dart` 209, both under 350.
- **Bare catch.** `zorphy/lib/src/cli/runner.dart:81` is the CLI's top-level
  boundary, so it names the type: `} on Object catch (e) {`.
- **Signed zero.** `-0.0` folding is the deliberate #1197 contract (documented
  on `_canonicalDouble` and in `specs/844-intent-descriptor/tdd/cycle-log.md`
  Cycle 6); the older `intent_digest_evaluated_test.dart` row still expected
  `-0.0` preserved. The stale row now asserts the documented canonical form
  (`0.0`) and is retitled. This also clears the knock-on
  `mutation_scope_guard_test` row, which runs `dart test test/runtime/`.
- **MCP argument error.** The hardened server answers `-32602` for a missing
  required argument (`specs/1198-mcp-server-hardening`); the old
  `mcp_tools_test.dart` row still read a text result. It now asserts the
  protocol error code and that the message names the argument, matching
  `zorphy_mcp_server_test.dart`.
- **API golden.** Regenerated with `zorphy/tool/api_summary_regenerate.sh`.
- **TDD backfill.** Added `specs/1198-mcp-server-hardening/tdd/test-list.md`
  and `specs/1199-analysis-options-lint-baseline/tdd/test-list.md` from their
  cycle logs.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart test/release/tdd_backfill_completeness_test.dart test/audit/no_bare_catch_audit_test.dart test/runtime/intent_digest_evaluated_test.dart test/api/api_summary_golden_test.dart`
  → `00:35 +21: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/ test/cli/mcp_tools_test.dart`
  → `07:10 +52: All tests passed!`
- `cd zorphy_annotation && dart test -j 2 test/intent_test.dart`
  → `00:00 +8: All tests passed!`
- `dart analyze --fatal-warnings` in `zorphy` and in `zorphy_annotation`
  → exit 0, zero errors and zero warnings (info-level diagnostics only).
