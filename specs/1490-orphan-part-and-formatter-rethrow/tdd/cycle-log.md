# TDD cycle log — #1490 refuse orphan part + rethrow formatter errors

The two #1490 regression tests and the `_format` seam were added first (commit
`db08a0de`, "test: #1490 add failing regression tests + _format test seam
(red)"); the library fix landed in the follow-up green commit `b2af79aa`
("fix: #1490 refuse orphan part + rethrow formatter errors"). Both records
below were captured on this machine by running the focused slice against the
named trees.

## Cycle 1 — RED: orphan-part refusal and formatter fail-loud (pre-fix tree `db08a0de`)

Command (from the `zorphy/` package directory, against the pre-fix tree):

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_test.dart test/shared_part_builder_emission_test.dart`

**RED evidence:**

→ `00:19 +17 -2: Some tests failed.`

Excerpt:

```text
00:15 +15 -1: test/shared_part_builder_emission_test.dart: _format formatter failure (#1490) unparseable emitted Dart throws InvalidGenerationSourceError, not the raw source [E]
  Expected: throws formatter failure names the dart_style cause
    Actual: <Closure: () => String>
     Which: returned 'class { broken ('

00:16 +16 -2: test/shared_part_builder/builder_core_test.dart: a library without the part directive is refused (--> fix:) and writes no output [E]
  Expected: throws refusal message mentions --> fix:
    Actual: <Instance of 'Future<void>'>
     Which: emitted <null>

00:19 +17 -2: Some tests failed.
```

Failing tests: the orphan-part refusal (a library without the part directive
was written instead of refusing with a `--> fix:` message and no output) and
the formatter fail-loud (unparseable emitted Dart was returned as raw source
instead of throwing `InvalidGenerationSourceError`).

## Cycle 1 — GREEN (post-fix trees `b2af79aa`, re-run at PR head `842635fd`)

Command (from the `zorphy/` package directory, against the PR head):

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_test.dart test/shared_part_builder_emission_test.dart`

**GREEN evidence:**

→ `00:22 +20: All tests passed!`

Both #1490 regressions pass (orphan refusal with the `--> fix:` message and no
output; formatter failure rethrown as `InvalidGenerationSourceError` naming
the dart_style cause), plus the negative control and master's #1438
per-session package-graph regression.

<!-- tdd cycle-log — arrrrny/zorphy#1505 fixes round, pool task 0e93ec85-0335-47b0-8543-dec77c537f93 -->