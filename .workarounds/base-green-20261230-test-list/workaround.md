# Workaround record — restore master green after PR #1627

## Why

Fresh `origin/master` failed
`zorphy/test/release/tdd_backfill_completeness_test.dart` because PR #1627
added spec `1576-import-resolver-symlink-tokens` with a cycle log but no
`tdd/test-list.md`.

Why a clean green turned red minutes later:

- The previous base repair certified master green at 16:17 UTC, before PR
  #1627 merged.
- PR #1627 merged at 16:22 UTC with its hosted CI run still pending — the
  merge comment records `ci: ciPending` with `oldestQueued=~135m` — and the
  merge's `closed` event then cancelled the queued run. The long `test` job
  never reported a failing result to block the merge.
- The post-merge push run on master exposed the missing test list, turning
  the base red and locking every open PR on a base repair.

Tracking issue: https://github.com/arrrrny/zorphy/issues/1663

Command that failed:

```sh
cd zorphy
dart test -j 2 test/release/tdd_backfill_completeness_test.dart
```

Expected: every `specs/*/` directory carries `tdd/test-list.md`.

Actual: the completeness guard reported
`1576-import-resolver-symlink-tokens` missing that artifact.

## What

Files changed:

- `specs/1576-import-resolver-symlink-tokens/tdd/test-list.md` — added the
  missing backfilled acceptance/unit test list traced to
  `zorphy/test/cli/services/import_resolver_test.dart` and
  `zorphy/test/runtime/import_resolver_test.dart`.
- `.github/workflows/ci.yaml` — added a dedicated, fast
  `tdd_backfill_completeness` PR job that runs the guard from `zorphy`, so a
  missing test list reports its own named check before the long test job
  queues.
- `.github/workflows/dart.yml` — added the same gate to the fast
  `version_sync` job of the master push workflow so a post-merge regression
  fails before the heavy sweep starts.
- `.github/workflows/version-sync.yaml` — added the gate to the
  non-cancelling workflow that already protects the lockstep invariant, so a
  rapid merge train can no longer cancel the only completed verdict.
- `zorphy/test/release/tdd_backfill_completeness_test.dart` — pins the gate's
  wiring in all three workflows so a future edit cannot silently drop it.

No source or generated-code workaround is present. The test-list file is the
proper implementation artifact required by the existing TDD completeness
gate, and the workflow wiring makes that gate impossible to cancel away.

## Proper implementation plan

No source workaround remains. Keep the spec test list current whenever a
feature spec directory is added or retained on `master`.

## Exit criteria

- The targeted completeness test is green (including the workflow-wiring
  assertions).
- The fresh base full documented suite is green after the repair commit.
- `dart analyze --fatal-warnings` is green across the package suite.
- The base-fix PR is merged and `origin/master` is re-certified.
