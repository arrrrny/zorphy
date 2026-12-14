# 1105 — mutation ratchet: survivors in the promoted batch

## Problem

The scheduled ratchet promoted a 4-mutant batch (3 files) and swept it, but
`mutation_test` aborted before grading a single mutant:

```text
Error: Running the test commands failed with unmodified code! Aborting.
```

The ratchet's report reader then recorded a MISSING REPORT block, which the
issue templates as if it were a survivor.

## Root cause

The last step of the manifest's first rung
(`scripts/mutation_test_command.sh`) is a non-writing format check over
**every** source in `zorphy/mutation-scope.xml`:

```bash
dart format --output=none --set-exit-if-changed "${targets[@]}"
```

Three scoped files were unformatted under the SDK the sweep runs
(`stable`, 3.14.3 at the time): `classify.dart`, `private_helpers.dart` and
`version_checker.dart`. The check fails on the unmutated tree, so
`mutation_test` treats the preflight as a red baseline and aborts. The drift
came from a formatter release, not from the promoted batch.

## Fix

- Reformat the tree with the current SDK (the 3 scoped sources and 3 test
  files the CI `format` job also flagged).
- Add `zorphy/test/release/mutation_scope_format_test.dart`, which pins the
  same invariant the sweep's rung asserts: the manifest keeps a non-writing
  format check, and every scoped source is format-clean.

## Acceptance

- The format check over the whole mutation scope exits 0.
- The CI `format` job's whole-tree check exits 0.
- The new release test fails before the reformat and passes after it.
