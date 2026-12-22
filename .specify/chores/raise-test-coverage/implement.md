# Chore Implementation: Maximize zorphy test coverage

- **Slug**: raise-test-coverage
- **Implemented**: 2026-12-22
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

Added tests that execute behaviour the suite only ever exercised in child
processes (or not at all), so `dart test --coverage` finally measures it. The
headline is the MCP server: its stdio suites spawn a separate VM, which the
coverage collector cannot see, so the whole MCP tree was effectively unmeasured
even though it was behaviourally covered. Running the same `main` entrypoint
in-process through `IOOverrides` turned that around. The CLI command suites were
extended with their uncovered branches at the same time.

Measured with the repository gate (`bash scripts/check_coverage.sh --min 0`,
full suite, the CI pin `zuraffa_ci ^0.5.0`): **98.45% (11,713 / 11,897
executable lines)**, against the previous floor of 95.85% and the stale
pre-chore report of 95.26%. The floor is raised to **98.0** with it (headroom
for the Linux CI leg), in `coverage-floor.txt` and `recordedFloor`.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `zorphy/test/mcp/zorphy_mcp_server_in_process_test.dart` | added | Runs the real MCP `main` in the test isolate with scripted stdin and captured stdout/stderr: protocol methods, notification semantics, malformed input, every declared tool, invalid-argument envelopes, creator failures, workspace confinement (lexical, absolute, symlink, dangling and relative-target links, link cycle), and a broken stdin stream. The MCP tree went from ~62 measured lines to 471/493. |
| `zorphy/test/cli/commands/inspect_commands_test.dart` | modified | List filters (generated files, non-Dart, non-archetype declarations), the JSON validation report with optional members, a clean project (exit 0), doctor dry-run JSON and text output, and the default stdio sink constructors. 5 → 13 tests. |
| `zorphy/test/cli/commands/entity_commands_test.dart` | modified | Union string-form variants, the intent `--replay-safe` flag, creator failure paths for create/new/enum/from-json, a successful add-field, and from-json inference of nullable keys, nested objects, object lists and scalar types. 10 → 21 tests. |
| `zorphy/coverage-floor.txt` | modified | `95.85` → `98.0`: the floor ratchets up to the new measurement, never down. |
| `zorphy/test/release/coverage_floor_ratchet_test.dart` | modified | `recordedFloor` moves with the floor, as the ratchet requires. |

## Verification

- `dart test test/mcp/zorphy_mcp_server_in_process_test.dart` → 6 tests, all passed.
- `dart test test/cli/commands/` → 34 tests, all passed.
- `dart analyze --fatal-infos` on every changed file → no issues.
- `dart format --set-exit-if-changed` on every changed file → clean.
- `bash scripts/check_coverage.sh --min 0` → `coverage: zorphy 11713 / 11897 executable lines covered (98.45%)`.
- `dart test test/release/coverage_floor_ratchet_test.dart` → 4 tests, all passed with the raised floor.
- `bash scripts/check_test_pairing.sh` → OK (no `lib/` change).
- `bash scripts/tdd_artifact_gate.sh --base origin/master --head HEAD` → pass (no `lib/` change).

## Deviations from Assessment

The assessment expected several small targeted files after the MCP suite. The
fresh report showed the remaining gaps are 1–15 lines per file, so the work stops
after the two largest clusters (MCP, CLI commands) instead of scattering dozens
of one-line tests. The floor raise is kept conservative for CI headroom.

The speckit chore sub-commands are not installed as skills in this session, so
the assess/implement/pr lifecycle was executed by hand from the in-repo command
templates (`.specify/extensions/chore/commands/`).

## Follow-ups

- The remaining ~227 uncovered lines are single branches (emitter shape enums,
  validator checks, migration scans); each is its own small test.
- `lib/src/mcp/zorphy_mcp_server.dart`'s write-failure `exit(1)` path cannot be
  covered in-process (it would kill the runner); the subprocess contract suite
  covers it behaviourally.
