# Chore Implementation: Launch the merge gate detached from the agent step cap

- **Slug**: detached-gate-runner
- **Implemented**: 2026-12-23
- **Assessment**: ./assessment.md
- **Status**: applied
- **Issue**: https://github.com/arrrrny/zorphy/issues/1279

## Summary

Added `scripts/gate_detached.sh`, which starts the merge gate
(`./scripts/local_ci.sh`) in its own session (`setsid`, `nohup`, closed stdio)
under `zci run --status <path> --log <path>` and returns as soon as the status
document exists, so an agent shell step never holds the multi-hour gate open.
The document is the same `zci` vocabulary the merge brief already polls;
`zci status --status-file <path> --json` reads it. The 120s cap itself is the
agent harness's, not this repository's, so raising it is out of this repo's
scope; detaching is the issue's requested remedy and what landed here.

The launcher resolves the `zci` engine exactly like `scripts/local_ci.sh`
(explicit `$ZURAFFA_CI_PACKAGE`, sibling checkout, then the published
package), reads the gate's declared ceiling from the `# gate-timeout:` header
(5400s fallback, `--budget` overrides) and passes it as `zci run
--max-seconds`. `--dry-run` prints the launch without running it, and every
argument after `--` goes to the gate.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `scripts/gate_detached.sh` | added | the detached gate launcher |
| `zorphy/test/release/gate_detached_test.dart` | added | 9 cases against the real script + a fake `dart` |
| `AGENTS.md` | modified | "Long gates run detached (hard rule)" section |
| `scripts/README.md` | modified | `gate_detached.sh` reference |
| `.specify/chores/detached-gate-runner/assessment.md` | added | scoping record |
| `.specify/chores/detached-gate-runner/implement.md` | added | this report |

## Verification

- RED: `cd zorphy && dart test -j 2 test/release/gate_detached_test.dart`
  before the script existed →
  `PathNotFoundException … scripts/gate_detached.sh` · `+0 -9: Some tests failed.`
- GREEN: same command after the script →
  `+9: All tests passed!`
- `dart analyze --fatal-infos test/release/gate_detached_test.dart` in
  `zorphy/` → `No issues found!`
- `dart format --output=none --set-exit-if-changed
  test/release/gate_detached_test.dart` → exit 0 (0 changed).
- `bash -n scripts/gate_detached.sh` → clean.
- Dry run: `./scripts/gate_detached.sh --dry-run -- --job test --job prepare`
  → `--max-seconds 10800` (the gate's declared budget), `./scripts/local_ci.sh
  --job test --job prepare`, and the `zci status --status-file` poll line.
- End-to-end smoke with the real `zci` against a fake 8s gate:
  `./scripts/gate_detached.sh --status … --log … --heartbeat-seconds 2` →
  `gate detached (pid 68682)`; the immediate poll read
  `{"alive":true,"verdict":"aliveProgressing",…}` and the final poll
  `{"alive":false,"verdict":"done","exitCode":0,…}`; the log carried both
  gate lines. The launching call returned in under a second.

## Deviations from Assessment

- None. The assessment's preferred approach (a separate launcher, the gate
  untouched) is what landed; the macOS fallback (`nohup` without `setsid`)
  is documented in the script and the assessment's risk section.
