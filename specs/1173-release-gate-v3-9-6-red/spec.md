---
feature: 1173-release-gate-v3-9-6-red
issue: arrrrny/zorphy#1173
title: "release gate at v3.9.6: three release tests red on master"
status: implemented
labels: [bug, release, release-tooling, ci, tdd]
---

# Spec — 1173: the v3.9.6 release gate's red tests

## Problem

The release gate run for `v3.9.6` failed three `test/release/` tests, so
`scripts/publish.sh 3.9.6` aborted before publishing (the packages were then
published manually). Master was base-red for the gate:

- `test/release/module_size_test.dart` — three modules of the nine monoliths
  were over the 350-LOC ceiling.
- `test/release/mutation_scope_guard_test.dart` — the fast mutation scope
  (`dart test test/runtime/`) exited non-zero; the named failing test was
  `test/runtime/declared_type_text_evaluated_test.dart`.
- `test/release/tdd_backfill_completeness_test.dart` — two `specs/*/` carried
  no `tdd/test-list.md`.

## Requirements

- **FR-1** Every module of the nine monoliths is `<= 350` LOC
  (`test/release/module_size_test.dart`), with the decomposition done by
  moving cohesive units between existing part files or into a properly named
  new part that carries its paired asserting test.
- **FR-2** The fast mutation scope passes: `dart test -j 2 test/runtime`
  exits `0` and `test/release/mutation_scope_guard_test.dart` is green.
- **FR-3** Every `specs/*/` carries a `tdd/test-list.md`
  (`test/release/tdd_backfill_completeness_test.dart`).

## Acceptance

| ID | Criterion | Evidence |
|----|-----------|----------|
| AC-1 | `module_size_test.dart` green | `zorphy/test/release/module_size_test.dart` |
| AC-2 | `mutation_scope_guard_test.dart` green (runtime scope exits 0) | `zorphy/test/release/mutation_scope_guard_test.dart`, `zorphy/test/runtime/` |
| AC-3 | `tdd_backfill_completeness_test.dart` green | `zorphy/test/release/tdd_backfill_completeness_test.dart` |

## The named runtime test

`declared_type_text_evaluated_test.dart: valid types use the analyzer display
string` does NOT reproduce on master at `d5deff2d` on this host: it passes in
isolation, in the full `test/runtime/` suite (1301 tests), and after upgrading
the analyzer from the locked `14.7.0` to the resolvable `14.8.0`. No code
change is warranted for it; the evidence lives in `tdd/cycle-log.md`.
