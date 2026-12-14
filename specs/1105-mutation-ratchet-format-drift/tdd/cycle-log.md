# Cycle log — 1105: mutation ratchet format drift

## Cycle 1

The mutation sweep aborted before grading a mutant: the last step of the
manifest's first rung is a non-writing `dart format` check over every scoped
source, and three scoped files were unformatted under the SDK the sweep runs
(`stable`, 3.14.3 on the runner; the tree was last formatted with an earlier
stable). `mutation_test` reports that as "Running the test commands failed
with unmodified code!" and the ratchet's report reader records a MISSING
REPORT block instead of a survivor.

**RED evidence**

```text
$ cd zorphy && dart test -j 2 test/release/mutation_scope_format_test.dart
00:00 +1 -1: every scoped source is dart format clean [E]
  Expected: <0>
    Actual: <1>
  Changed lib/src/emission/boundary_codec_emitter/classify.dart
  Changed lib/src/emission/boundary_codec_emitter/private_helpers.dart
  Changed lib/src/cli/services/version_checker.dart
  Formatted 167 files (3 changed) in 0.51 seconds.
00:00 +1 -1: Some tests failed.
dart test -j 2 test/release/mutation_scope_format_test.dart → 00:00 +1 -1: Some tests failed.
```

**GREEN evidence**

```text
$ cd zorphy && dart format .
Formatted 421 files (7 changed) in 2.57 seconds.
$ cd zorphy && dart format --output=none --set-exit-if-changed .
Formatted 421 files (0 changed) in 2.73 seconds.
$ cd zorphy && dart test -j 2 test/release/mutation_scope_format_test.dart
00:00 +2: All tests passed!
```

The added test pins the same check the sweep's rung runs, so the invariant is
asserted by the suite instead of only by the preflight that aborts it.
