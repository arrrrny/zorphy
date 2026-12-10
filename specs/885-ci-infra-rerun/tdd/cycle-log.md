# Cycle Log — 885: the CI self-heal passes, and the scanner they grade

Append-only evidence. One entry per red-green-refactor cycle. This branch is a
tooling PR, and its mutation shards still grade `zorphy`'s own sources — so the
two entries below are the two kinds of change it carries.

## Cycle 1 — `ci_infra_rerun`: an unreadable log is not a healthy red

The census read each job log with `2>/dev/null … || true`, so a rate-limited or
failing `gh` answered an empty log — and an empty log carries no infrastructure
marker, which is exactly how a *real* red reads. A 126-run pass over `zorphy`
reported `0 re-run(s)` while every shutdown it looked at was unreadable.

**RED evidence (commands run, outputs excerpted):**

- Restoring the silent read and running the whole file:

  ```bash
  cd zorphy && dart test test/release/ci_infra_rerun_test.dart
  ```

  ```text
  Failing tests:
    test/release/ci_infra_rerun_test.dart: ci_infra_rerun.sh re-run decision a rate-limited job log fails the step instead of reading as real
    test/release/ci_infra_rerun_test.dart: ci_infra_rerun.sh re-run decision an unreadable job log fails the step too
  → 00:01 +16 -2: Some tests failed.
  ```

  (Corrected in review: this entry was recorded with a
  `--name 'rate-limited job log'` filter, which selects only one of the two
  cases and cannot produce the `+14 -2` count it carried. The command and
  output above are the re-run against the pre-fix script at `a1369938^`.)

**GREEN step.** The read is allowed to fail: a 403 counts as rate-limited,
anything else as unreadable, each is reported per job with the `gh` message, and
the pass exits 2 instead of reporting a clean sweep of runs it never judged —
the rule already applied to `run list`.

**GREEN evidence.** `cd zorphy && dart test test/release/ci_infra_rerun_test.dart`
→ `00:01 +18: All tests passed!`

## Cycle 2 — the declaration scanner, ported from #803

`declaration_scanner.dart` is the heaviest file in the mutation scope, so nearly
every branch's shard sweeps it and graded the same 16 survivors plus a
15-minute hang. This branch carries #803's fix so its own shards grade the fixed
file.

What the sweep was grading, and why it was unkillable:

- `j += 3` in the triple-quote branch: its `j = 3` mutant resets the cursor and
  spins on the same delimiter, so the shard reported `Timeouts: 1` with no
  diagnosis — a hang is not a verdict.
- `depth <= 0` twice: `depth` is only decremented past a positive value, so it
  cannot go negative; the negative arm no input reaches is a mutant no test can
  kill.
- `_secondDeclPattern`'s modifier alternation and its trailing `*` identifier
  class: the caller asks `hasMatch`, so neither could change an answer.
- The `eqIdx < parenIdx` guard in `_looksLikeFunction`: `_functionPattern` only
  matches `Type name(`, so no `=` can precede the `(` — dead code.

**RED evidence (commands run, outputs excerpted):**

- Before the cursor guard, the `j += 3` → `j = 3` mutant never terminates:

  ```bash
  cd zorphy && dart test test/runtime/declaration_scanner_survivors_test.dart
  ```

  ```text
  # shard 4, the same mutant: Command time out after: 0:15:00 — Timeouts: 1
  ```

- With the guard in place, the same mutant fails fast instead of hanging, and
  the string-lexing cases name it:

  ```bash
  cd zorphy && dart test test/runtime/declaration_scanner_survivors_test.dart
  ```

  ```text
  → 00:00 +44 -3: Some tests failed.
    string lexing (L222-L244, L256-L267, L339-L346) a triple-quoted literal hides its braces and semicolons
  ```

**GREEN step.** `requireForwardScan` turns a revisited index into a
`StateError` (asserted directly, the way `nextScanLine` is), the two `depth`
reads are `depth == 0`, the redundant regex parts and the dead guard are
deleted, and `Set`-free bookkeeping is left untouched — the change is confined
to the scanner.

**GREEN evidence.** A local sweep of the file with the survivors and orchestrator
suites: `Found mutations: 121`, `Undetected Mutations: 0 (0.00%)`,
`Timeouts: 0` — down from 143 mutants with 16 undetected and one timeout.

## Cycle 3 — the review findings on the two files above

CodeRabbit's rounds at 05:49 and 09:15 on the pushed head named eight still-valid
gaps in `ci_infra_rerun.sh`, one in `declaration_scanner.dart` and one in the
test harness. Each is fixed with the test that proves it.

**RED evidence (commands run, outputs excerpted):**

- Against the pre-fix script, the whole rerun suite:

  ```bash
  cd zorphy && dart test test/release/ci_infra_rerun_test.dart
  ```

  ```text
  Failing tests:
    test/release/ci_infra_rerun_test.dart: ci_infra_rerun.sh re-run decision a failing gh run view fails the step instead of reading as done
    test/release/ci_infra_rerun_test.dart: ci_infra_rerun.sh re-run decision a refused re-run fails the pass instead of reporting success
    test/release/ci_infra_rerun_test.dart: ci_infra_rerun.sh re-run decision a verdict outside the 20k tail still keeps the shard red
    test/release/ci_infra_rerun_test.dart: ci_infra_rerun.sh re-run decision a zero-padded --since-hours is decimal, not octal
    test/release/ci_infra_rerun_test.dart: ci_infra_rerun.sh re-run decision an unfinished run is counted when gh exports "" as its conclusion
  → 00:02 +18 -5: Some tests failed.
  ```

- Against the pre-fix scanner, the neighbour case:

  ```bash
  cd zorphy && dart test test/runtime/declaration_scanner_survivors_test.dart \
    --name 'digit-led'
  ```

  ```text
  → 00:00 +1 -1: Some tests failed.
    shared-line declarations (L114-L133, L320-L336) a digit-led neighbour name is not a second declaration
  ```

**GREEN step.** The census keeps unfinished runs whose `gh` conclusion is `""`
as well as `null`; the `--limit` warning counts fetched runs through a header
line instead of the filtered census; validated integers are normalized to
decimal so `--since-hours 08` is eight hours; a failed job-list read preserves
its diagnostic and counts as unreadable (exit 2); the verdict markers are
matched against the whole log, not the 20k tail; a refused `gh run rerun` is
counted and fails the pass after the remaining jobs; the scanner's neighbour
check accepts `$?[A-Za-z_]` so a digit-led comment is not a phantom conflict;
and the harness fails setup when `chmod +x` fails.

**GREEN evidence.**

```bash
cd zorphy && dart test -j 2 test/release/ci_infra_rerun_test.dart \
  test/runtime/declaration_scanner_survivors_test.dart
```

```text
→ 00:02 +72: All tests passed!
```
