# Chore Assessment: Maximize zorphy test coverage

- **Slug**: raise-test-coverage
- **Created**: 2026-12-22
- **Source**: pasted text (session objective: "maximize the test coverage using /chore-whole on a tmp clone and open a PR", plus a stale `zci coverage` report at 95.26% against a 95.85% floor)
- **Verdict**: in scope
- **Size**: medium

## Report (summarized)

The objective asks to maximize the measured line coverage of the `zorphy`
package (the only package in this monorepo with hand-written `lib/` behaviour,
measured by `bash scripts/check_coverage.sh --min "$(cat zorphy/coverage-floor.txt)"`).
The pasted report showed 11,299/11,861 executable lines (95.26%) against the
committed floor of 95.85% — a red gate. The report predates the MCP split, so
its per-file line numbers no longer match master; the fresh measurement is the
authority.

## Summary

Add tests that exercise uncovered behaviour, and lock the gain in by raising
`zorphy/coverage-floor.txt` together with `recordedFloor` in
`zorphy/test/release/coverage_floor_ratchet_test.dart` (the ratchet only moves
up). This is a chore: no user-facing capability is added and nothing is
broken; the deliverable is test coverage and the floor.

## Findings

The largest single gap is the MCP server tree
(`zorphy/lib/src/mcp/zorphy_mcp_server.dart` and its parts). It is fully
covered behaviourally by `zorphy/test/mcp/zorphy_mcp_server_test.dart`, but
that suite drives the server as a **child process**, and `dart test
--coverage` measures only the parent isolate: the child VM contributes zero.
The same applies to every other subprocess-driven assertion.

The fix is to run the same `main` entrypoint **in the test isolate** through
`IOOverrides` (fake stdin/stdout/stderr, available in the current SDK) and
assert the JSON-RPC lines it writes. That is a test-only change: the server
code is not touched, so no paired-source, TDD-artifact or mutation-scope
obligation is triggered (AGENTS.md rules 6-9 apply to `lib/` changes).

The remaining gaps are ordinary missing branch tests in emitters and CLI
commands, each a handful of lines.

## Constitution Check

- **Rule 1 (100% code_builder)**: no emission path is touched.
- **Rule 2 (clean analyze)**: new tests must keep `dart analyze --fatal-infos`
  clean.
- **Rule 5 (wire-capability matrix)**: no field-kind behaviour changes.
- **Rules 6-8 (mutation scope)**: no hand-written `lib/` source is added or
  changed, so nothing enters or leaves the manifest. New tests can only kill
  more mutants.
- **Rule 9 (paired tests) / TDD gate**: no `lib/` change, so no pair and no
  `specs/*/tdd/cycle-log.md` RED record is owed; the new tests supplement
  existing pairs.
- **Release/coverage ratchet**: raising the floor moves
  `coverage-floor.txt` and `recordedFloor` in the same commit, never down.

## Affected Paths

- `zorphy/test/mcp/zorphy_mcp_server_in_process_test.dart` (new): in-process
  stdio session, protocol edges, every tool, bad arguments, confinement.
- Further targeted test files for the remaining uncovered branches, decided
  from the fresh coverage report.
- `zorphy/coverage-floor.txt` and `zorphy/test/release/coverage_floor_ratchet_test.dart`:
  the raised floor, if the measured gain justifies one.

## Proposed Approach

1. Run the coverage gate for a fresh baseline on master.
2. Add the in-process MCP suite first (biggest gap, highest confidence).
3. Target the next largest gaps from the fresh report, smallest test per
   uncovered branch, keeping each test asserting behaviour (never a bare
   "line executed" call).
4. Re-run the gate, then raise the floor to the new measured value (rounded
   down for headroom) with the ratchet constant.
5. `dart analyze`, `dart format`, full suite green, then PR.

## Verification

- `dart analyze --fatal-infos` in `zorphy/` → clean.
- `dart test` in `zorphy/` → green.
- `bash scripts/check_coverage.sh --min "$(cat zorphy/coverage-floor.txt)"` from
  the repo root → pass with the new floor.
- `dart test test/release/coverage_floor_ratchet_test.dart` → the floor ratchet
  agrees with `recordedFloor`.

## Risks & Considerations

- The in-process suite must never reach `exit()` on the failure path (it would
  kill the test runner); the write-failure branch stays uncovered in-process
  and is already covered behaviourally by the subprocess contract suite.
- Temp clones are transient: work must be pushed before the environment may
  clean it.
