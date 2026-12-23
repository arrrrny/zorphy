# Chore Assessment: Launch the merge gate detached from the agent step cap

- **Slug**: detached-gate-runner
- **Created**: 2026-12-23
- **Source**: https://github.com/arrrrny/zorphy/issues/1279 (GitHub issue, allowlisted host)
- **Verdict**: in scope
- **Size**: small

## Report (summarized)

A merge gate `./scripts/local_ci.sh` (PR #1270 head `718c871a`, wrapped by
`gate-run.sh --budget 10800`) was killed after 121s, exit 143 (TERM). The cap
was the agent harness's own shell step cap (120s on the shared host lviv), not
the repo's `# gate-timeout: 10800` budget and not load on the gate: it had
reached job 10/20 with nothing red. A second occurrence on riga (PR #1278)
reported the same shape, and a relaunch **detached** from the tool call (setsid
+ the `zci status` document) then passed all 20 jobs in 115m19s. The issue's
requested change: no change in this repo's gate; long gates must run detached
from the invoking call and be polled through `zci status --status-file`.

## Summary

Encode the in-repo half of the request: a launcher that starts the merge gate
in its own session, publishes the live run as a `zci` status document, and
returns immediately, so no agent shell step ever holds the gate open. The 120s
cap itself lives in the agent harness, not this repository, so it cannot be
raised here; detaching is the durable remedy the issue asks for.

## Constitution Check

- **Rule 1 (100% code_builder)**: no emission path is touched.
- **Rule 2 (clean analyze)**: the new Dart test must stay
  `dart analyze --fatal-infos` clean.
- **Rules 6-8 (mutation scope)**: no `zorphy/lib/` source is added or changed,
  so the manifest, registry and ledger are untouched.
- **Rule 9 (paired tests)**: a shell script is not a hand-written package
  source under `lib/`, so no 1:1 pair is owed; the script's behaviour is still
  covered by a Dart test that runs the real script against a fake `dart`.
- **TDD gate**: no `zorphy/lib/**` change, so no `specs/*/tdd/cycle-log.md`
  RED record is owed by the artifact gate; the brief's TDD mandate is honoured
  by keeping the test's red output.
- **Host safety / test concurrency**: the test keeps `-j 2` and never runs the
  real gate; the launcher starts the gate detached instead of blocking a
  bounded step.

## Findings

- The cap belongs to the invoking tool call: `gate-run.sh` already runs the
  gate detached under `bounded-command.sh` with a durable log and a
  `zci`-shaped status document, but the agent call that launches it still
  waits, and is killed at 120s. The fix that let the referenced merge proceed
  was to launch without waiting and poll `zci status --status-file`.
- The repo has no launcher for that pattern; every gate invocation is written
  by hand in the brief, and `scripts/local_ci.sh` is the gate itself (budget:
  `# gate-timeout: 10800`, per-step ceiling 90m).
- `zuraffa_ci` >= 1.4.0 provides `zci run --status/--log` and
  `zci status --status-file`, the same document vocabulary the merge brief
  already polls. `scripts/check_coverage.sh` and `scripts/ci_queue_janitor.sh`
  already show the engine-resolution pattern this launcher reuses.

## Affected Paths

- `scripts/gate_detached.sh` (new) — detached launcher + status document.
- `zorphy/test/release/gate_detached_test.dart` (new) — behaviour of the real
  script against a fake `dart`.
- `AGENTS.md` — the "Long gates run detached (hard rule)" section.
- `scripts/README.md` — the script reference.
- `.specify/chores/detached-gate-runner/` — this assessment and the implement
  report.

## Proposed Approach

**Preferred**: add `scripts/gate_detached.sh`. It resolves the `zci` engine the
same way `scripts/local_ci.sh` does (explicit `$ZURAFFA_CI_PACKAGE`, sibling
checkout, then the published package), reads the gate's declared ceiling from
the `# gate-timeout:` header (5400s fallback, `--budget` overrides), and
launches

```
setsid nohup zci run --cwd <repo> --status <path> --log <path> \
    --heartbeat-seconds 15 --max-seconds <budget> --kill-after 30 \
    -- ./scripts/local_ci.sh <gate args...>
```

with all stdio redirected, then waits only for the status document to appear
(the launch receipt) and prints the status/log paths and the exact
`zci status --status-file` poll command. `--dry-run` prints the launch.

**Alternatives**:
- Extend `scripts/local_ci.sh` with a `--detach` flag: rejected by the issue
  itself ("no change in this repo's gate") and it would make the gate adapter
  own process management.
- Documentation only: leaves every agent to reinvent the detach idiom, which
  is exactly how the two kills happened.

**Paths likely to change**:
- `scripts/gate_detached.sh`
- `zorphy/test/release/gate_detached_test.dart`
- `AGENTS.md`
- `scripts/README.md`

**Verification to run**:
- RED/GREEN: `cd zorphy && dart test -j 2 test/release/gate_detached_test.dart`
- `dart analyze --fatal-infos test/release/gate_detached_test.dart`
- `dart format --output=none --set-exit-if-changed` on the touched Dart path
- an end-to-end smoke with the real `zci` against a fake 8s gate, polling the
  status document to `done`.

## Risks & Considerations

- Low blast radius: a new opt-in script plus documentation; no library code,
  no CI wiring, no existing command changed.
- The 120s harness cap remains; the launcher makes it unreachable by holding
  the call only until the status document exists.
- A detached gate outlives the caller: the status document and log are the
  only handles, so both paths are printed and the budget is enforced by
  `zci run --max-seconds`.
- `setsid` is Linux; on hosts without it the launcher falls back to
  `nohup` + closed stdio, which survives the parent but not a kill of the
  caller's whole process group.

## Open Questions

- None: the issue explicitly scopes the change to the invocation, not the
  gate.
