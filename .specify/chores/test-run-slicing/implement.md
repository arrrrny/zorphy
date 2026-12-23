# Chore Implementation: Slice wide `dart test` runs into bounded invocations

- **Slug**: test-run-slicing
- **Implemented**: 2026-12-23
- **Assessment**: ./assessment.md
- **Status**: applied
- **Issue**: https://github.com/arrrrny/zorphy/issues/1288

## Summary

Added `scripts/test_slices.sh`, which turns any wide `dart test` selection into
bounded invocations: paths are expanded (files, or directories recursively to
`*_test.dart`), sorted and de-duplicated, grouped by top-level test area, and
each group is chunked at `--max-files` (default 6) with every chunk run as its
own `dart test -j 2` from the package directory. It stops at the first failing
slice with that slice's exit code; `--keep-going` runs all slices and exits
non-zero if any failed; `--dry-run` prints the plan. `AGENTS.md` now carries the
matching hard rule. The 600s cap itself is the agent harness's
(`bounded-command` in the forklift briefs), not this repository's, so raising
it is out of this repo's scope; the issue's "until then, slice by area" half is
what landed here.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `scripts/test_slices.sh` | added | the bounded-slice runner |
| `zorphy/test/release/test_slices_test.dart` | added | 8 cases against the real script + a fake `dart` |
| `AGENTS.md` | modified | "Test-run slicing (hard rule)" section |
| `scripts/README.md` | modified | `test_slices.sh` reference |
| `.specify/chores/test-run-slicing/assessment.md` | added | scoping record |
| `.specify/chores/test-run-slicing/implement.md` | added | this report |

## Verification

- RED: `cd zorphy && dart test -j 2 test/release/test_slices_test.dart` →
  `+0 -8: Some tests failed.` (every case: `PathNotFoundException … scripts/test_slices.sh`).
- GREEN: same command → `+8: All tests passed!`.
- Real run: `./scripts/test_slices.sh test/emission/intent_emitter_test.dart
  test/emission/union_root_factories_and_statics_test.dart` →
  `+39: All tests passed!` in 1m48s (one bounded slice under the 600s cap).
- Plan: `./scripts/test_slices.sh --dry-run` on the issue's 12-file selection
  (the files that still exist on master) → 8 slices of at most 6 files,
  grouped by area, instead of one command.
- `dart analyze test/release/test_slices_test.dart` in `zorphy/` → clean.

## Deviations from Assessment

- The issue's exact command names two files that no longer exist on master
  (`test/parser/declared_type_text_test.dart`,
  `test/generation/issue_1272_imported_intent_fields_test.dart`); the dry-run
  demonstration uses the selection's files that exist today.
- Raising the 600s harness default is not possible from this repository; the
  PR body says so and points at the harness-owned briefs.
