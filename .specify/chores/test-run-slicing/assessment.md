# Chore Assessment: Slice wide `dart test` runs into bounded invocations

- **Slug**: test-run-slicing
- **Created**: 2026-12-23
- **Source**: https://github.com/arrrrny/zorphy/issues/1288 (GitHub issue, allowlisted host)
- **Verdict**: in scope
- **Size**: small

## Report (summarized)

A 12-file `dart test -j 2` slice (parser, runtime, generation, validator and
emission files) was killed at the agent harness's `bounded-command --timeout
600` cap on the shared host moskva, exit 124. The follow-up in the issue shows
the two "did not complete" files pass alone in narrower invocations
(`+39: All tests passed!`), and the one genuinely red case fails identically on
the pristine head — so the kill was the wall-clock/compile cost of the wide
slice, not a hang. The requested change: raise the default test-step cap, or
keep wide slices to ~6 files; until then agents should slice test runs by area
instead of one command.

## Summary

Encode the in-repo half of the request: a `dart test` invocation is bounded to
one area / ~6 files, with a runner that turns any wide selection into several
bounded invocations. The 600s cap itself lives in the agent harness (the
forklift brief's `bounded-command` default), not in this repository, so raising
it is not a change this repo can make; slicing is the durable remedy here and
is exactly what the issue asks agents to do "until then".

## Constitution Check

- **Rule 1 (100% code_builder)**: no emission path is touched.
- **Rule 2 (clean analyze)**: the new test must stay `dart analyze --fatal-infos`
  clean.
- **Rules 6-8 (mutation scope)**: no `zorphy/lib/` source is added or changed,
  so the manifest, registry and ledger are untouched.
- **Rule 9 (paired tests)**: a shell script is not a hand-written package
  source under `lib/`, so no 1:1 pair is owed; the script's behaviour is still
  covered by a Dart test that runs the real script against a fake `dart`.
- **TDD gate**: no `zorphy/lib/**` change, so no `specs/*/tdd/cycle-log.md`
  RED record is owed by the artifact gate; the brief's TDD mandate is honoured
  by writing the test first and keeping its red output.
- **Host safety / test concurrency**: the runner keeps `-j 2` and each
  invocation is bounded, never a whole-filesystem scan.

## Findings

- The 12-file command in the issue mixes six areas. On this host a 2-file
  emission slice runs in ~1m48s (`+39: All tests passed!`), so a ~6-file cap
  keeps a slice comfortably under 600s while one 12-file command did not.
- `scripts/local_ci.sh` already owns the merge-gate budget (`--step-timeout
  90m`, `# gate-timeout: 10800`), so the full suite is not affected by this
  chore; the gap is the ad-hoc slice an agent runs by hand.
- No existing script slices test selections; `scripts.yaml`'s `test` task runs
  each whole package suite, which is the merge gate's shape, not an agent's.

## Affected Paths

- `scripts/test_slices.sh` (new) — expand, group by area, chunk, run.
- `zorphy/test/release/test_slices_test.dart` (new) — behaviour of the script
  against a fake `dart`.
- `AGENTS.md` — the test-run slicing rule.
- `scripts/README.md` — the script reference.
- `.specify/chores/test-run-slicing/` — this assessment and the implement
  report.

## Proposed Approach

1. Write the Dart test first (red: the script does not exist).
2. Add `scripts/test_slices.sh`: resolve paths from the package directory,
   expand directories to `*_test.dart`, sort/dedupe, group by top-level area,
   chunk at `--max-files` (default 6), run `dart test -j 2` per chunk from the
   package, stop at the first failure (`--keep-going` to continue), `--dry-run`
   to print the plan.
3. Add the AGENTS.md rule and the scripts/README.md entry.
4. Verify: the new test green, `dart analyze` on the touched test path, and a
   dry run of the issue's own 12-file selection showing the slices.

## Risks

- Low blast radius: a new opt-in script plus documentation; no library code,
  no CI wiring, no existing command changes.
- The 600s harness cap remains; the script makes it much harder to hit it by
  accident, but it cannot raise it.
