# Scripts

This directory contains utility scripts for the Zorphy monorepo.

## Monorepo tasks (`scripts.yaml` + `sip_cli`)

Per-package work runs through [`sip_cli`](https://pub.dev/packages/sip_cli),
declared in the root `scripts.yaml`:

```bash
dart pub global activate sip_cli   # once per machine
sip list                          # every task
sip run analyze                   # dart analyze in all four packages
sip run format                    # dart format in all four packages
sip run test                      # dart test -j 2 in all four packages
sip run pub get                   # dart pub get in all four packages
sip run ci quick                  # version-sync guard
sip run release dry-run        # with ZORPHY_RELEASE_VERSION=3.9.2
sip run hooks install             # register the hooksman git hooks
```

The four packages are `zorphy_annotation`, `zorphy`, `zorphy_migrator` and
`zorphy/example`. `scripts/run_analyze.sh` is a thin `sip run analyze` wrapper.

## Git hooks (`hooksman`)

Git hooks are Dart/shell sources under `hooks/`, registered by
[`hooksman`](https://pub.dev/packages/hooksman) (a root dev dependency):

```bash
dart pub get                     # root tooling
dart run hooksman register       # once per clone (or: sip run hooks install)
```

`register` compiles the sources into `.dart_tool/hooksman/executables/`, writes
shims into `hooks/_/` (gitignored) and sets `core.hooksPath=hooks/_`.

- `hooks/pre_commit.dart` — staged `*.dart`: `dart format --output=none
  --set-exit-if-changed` and `dart analyze --fatal-infos`; staged
  `pubspec.yaml`: `scripts/check_version_sync.sh`; staged `lib/**.dart`: an
  advisory `scripts/tdd_artifact_gate.sh` (CI enforces it on the PR).
- `hooks/pre_push.sh` — the quick release guard (`sip run ci quick`) plus
  `scripts/check_stacked_pr_integrity.sh`, with git's ref lines buffered so the
  gate still reads them from stdin. `STACK_REBASE_OK=1 git push …` keeps its
  documented bypass.
- Automation bypasses everything with hooksman's own `HOOKSMAN=0`, `SKIP=1` or
  `SKIP=true`.

## Available Scripts

### `publish.sh`

**Publish `zorphy_annotation`, `zorphy` and `zorphy_migrator` to pub.dev**

```bash
./scripts/publish.sh <version> [description] [--dry-run]
```

**Examples:**

```bash
# Standard release
./scripts/publish.sh 1.0.0 "Initial release"

# Prerelease
./scripts/publish.sh 3.0.0-dev.3

# Preview every step without changing anything
./scripts/publish.sh 3.0.0-dev.3 "Closure" --dry-run
```

**What it does:**

1. Publishes `zorphy_annotation` (tag: `annotation-vX.Y.Z`)
2. Publishes `zorphy` (tag: `vX.Y.Z`)
3. Publishes `zorphy_migrator` (tag: `migrator-vX.Y.Z`)

For detailed information, see:
- [PUBLISH_GUIDE.md](../PUBLISH_GUIDE.md) - Complete documentation
- [PUBLISH_QUICKREF.md](../PUBLISH_QUICKREF.md) - Quick reference

**Features:**

- ✅ Updates versions in `pubspec.yaml` files
- ✅ Updates `CHANGELOG.md` with release notes
- ✅ Commits changes to git
- ✅ Creates pull requests (if `gh` CLI is installed)
- ✅ Creates git tags
- ✅ Updates dependencies automatically
- ✅ Publishes to pub.dev

**Safety:**

- `--dry-run` prints the whole release and changes nothing
- Validates version format (X.Y.Z, with an optional prerelease such as `-dev.3`)
- Rejects unknown options
- Stops on errors (`set -e`)
- Commits before publishing
- Separate git tags for each package

**Requirements:**

- Bash shell (macOS/Linux)
- Git
- Dart SDK
- `sip_cli` (`dart pub global activate sip_cli`) — the gate delegates its
  per-package resolve/format/test steps to the root `scripts.yaml`
- `gh` CLI (optional, for PR creation)

---

**Note:** All paths in the script are relative to the monorepo root, so you can run it from anywhere:
```bash
# From monorepo root
./scripts/publish.sh 1.0.0 "Release"

# From any directory (with full path)
/Users/arrrrny/Developer/zorphy/scripts/publish.sh 1.0.0 "Release"
```

---

### `check_stacked_pr_integrity.sh`

**Pre-push gate against orphaned stacked PRs (issue #315).**

```bash
./scripts/check_stacked_pr_integrity.sh   # reads git's pre-push ref lines on stdin
```

For every ref being pushed with a non-fast-forward (force) update, it lists
merged PRs whose merge commit is an ancestor of the OLD (remote) tip but NOT of
the NEW (local) tip — "this force-push orphans these merged PRs" — and refuses
the push (exit 1). The push is allowed only with `STACK_REBASE_OK=1` exported,
after the orphaned PRs are re-targeted / reopened (or the stack re-merged).

- Wired as the `hooks/pre_push.sh` hook managed by `hooksman` — run
  `dart run hooksman register` once per clone (or `sip run hooks install`).
- Also run in CI by the `stacked_pr_integrity` job in `.github/workflows/ci.yaml`.
- The merged-PR inventory comes from `gh pr list`; inject `GH_PR_LIST_JSON`
  (JSON Lines) for offline / test runs.

### `sweep_merged_content.sh`

**Post-merge orphan sweep (issue #315).**

```bash
./scripts/sweep_merged_content.sh   # via gh; or GH_PR_LIST_JSON='…' for offline
```

For every PR closed-as-merged in the last 90 days, asserts its merge commit is
an ancestor of `master` (`SWEEP_BASE`, `SWEEP_DAYS` override). Any orphan gets
an `orphaned merge: #N content not on master` issue filed/reopened, and the
script exits non-zero. Runs from the `Stacked-PR Integrity Sweep` workflow
(weekly cron + on release) and as step 5 of `publish.sh`'s release gate.

### `run_analyze.sh`

**Analyze every package through `scripts.yaml`.**

```bash
./scripts/run_analyze.sh [sip run flags]
```

Reads the monorepo root from its own location and execs
`sip run analyze --bail`, which runs `dart analyze` in `zorphy_annotation`,
`zorphy`, `zorphy_migrator` and `zorphy/example`. Requires `sip_cli`
(`dart pub global activate sip_cli`).

### `check_lib_src_tree.sh`

**Pre-publish guard against silent internal-module deletions (issue #358).**

```bash
./scripts/check_lib_src_tree.sh [previous-ref]
```

Diffs the previous release tag's `lib/src` tree against the release tree and
fails (exit 1) when any file under `zorphy/lib/src`, `zorphy_annotation/lib/src`
or `zorphy_migrator/lib/src` was deleted. `3.0.0-dev.6` dropped
`zorphy/lib/src/merge/` (`MergeMode`/`MergeOrchestrator`) with no changelog
callout, breaking `implementation_imports` consumers at compile time — "internal"
is not "safe to delete silently" because the fleet documents
`implementation_imports` as a supported pattern.

- The previous ref defaults to the highest `v*` release tag in the clone
  (`annotation-v*` / `migrator-v*` are excluded by the glob).
- A deliberate deletion is still possible, but only loudly: export
  `ZORPHY_ALLOW_LIB_SRC_DELETIONS=1` to acknowledge it, and name the removal
  plus its replacement path in the changelog yourself.
- Wired as step 5b of `publish.sh`'s pre-publish gate.

### `check_cycle_log_structure.sh`

**Structural gate for the TDD record (PR #855, follow-up to #832).**

```bash
./scripts/check_cycle_log_structure.sh            # every specs/*/tdd/cycle-log.md
./scripts/check_cycle_log_structure.sh <log…>     # only the named logs
```

The cycle logs are written by appending a `## Cycle` heading at an anchor point
while the body is appended somewhere else, which silently corrupted the record
twice: #595 (row 63) and #597 (row 65) each landed a heading whose body, RED
evidence and rationale ended up inside row 60's section, evicting row 60's own
`r60-out` evidence. `tdd_artifact_gate.sh` cannot see that — it only asserts a
`**RED evidence**` marker was added for a `lib/` change. This gate reads the
whole file and fails (exit 1) on:

- a `## Cycle` heading that owns no body before the next `##` heading — the
  signature of a spliced shipment;
- a section carrying another row's evidence tokens (`r<N>-`, e.g. `r63-out`),
  where `<N>` is a row some heading in the same log declares. The section's own
  heading is judged too — that is where its traceability lives — so a foreign
  token there fails as well, without the heading counting as the section's body.
  A token starts on a boundary: the `r63-` embedded in an artifact name such as
  `doctor63-out` names no row. A token naming a PR rather than a row (`r814-` in
  row 66's "corrected by #814" section) is not foreign.

Exit 2 when there is no log to check — a gate that cannot see its input never
reports a pass. Wired into the `version_sync` CI job, so `scripts/local_ci.sh`
picks it up from the workflow; its behaviour is covered by
`zorphy/test/release/cycle_log_structure_check_test.dart`.

### `check_downstream_compat.sh`

**Downstream compatibility gate (issue #1045).**

```bash
./scripts/check_downstream_compat.sh
```

Mints a throwaway consumer package that depends on the latest PUBLISHED
`zuraffa_core` from pub.dev, with `zorphy_annotation` overridden to this
checkout's candidate, then runs `dart pub get`, `dart analyze --fatal-infos`
and a kernel compile of a minimal probe. It fails CLOSED when the candidate
annotation no longer compiles the published downstream, quoting the
incompatible member/signature from the compiler. Only a downstream on the same
caret major line (`^3.x`) is judged; a different major line prints a skip.

The escape hatch `ZORPHY_ALLOW_DOWNSTREAM_BREAK=1` is for an intentional
coordinated bump only and also requires a documented
`ZORPHY_DOWNSTREAM_BREAK_REASON`. Wired into `publish.sh`'s pre-publish gate
and the `downstream_compat` CI job (PRs touching `zorphy_annotation/lib/**`);
its behaviour is covered by `zorphy/test/release/downstream_compat_guard_test.dart`.

### `check_lockstep_consumer.sh`

**Lockstep consumer gate (issues #955, #1041).**

```bash
./scripts/check_lockstep_consumer.sh
```

Mints a throwaway consumer package that depends on this checkout's
`zorphy_annotation` by path, resolves it with `dart pub get`, and compiles a
`main()` typed on the BASE `ZorphyEntityDescriptor<T>` surface
(`principalKeyField` / `principalKeyOf`) PLUS a generated part in the shape the
PREVIOUS minor emitted (a union variant and a state slice with no wire member, a
value with a bounded `toWire`, an intent with `intentDigest`). Exit 0 means a
fresh consumer resolves and compiles; a member that leaves, or is added to, a
base interface is a compile error here instead of a broken downstream kernel.

3.3.3 moved the scalar accessors onto `ZorphySingleKeyDescriptor<T>` in a PATCH
release (#955); 3.7.0 added abstract wire members to the archetype bases
(#1041). In both cases the package's own suites stayed green because every
internal call site moved with the change; the first thing to notice was a
published consumer that a fresh `pub get` resolved onto the new annotation.
The gate also answers the release checklist question "does the base surface
still admit parts generated by the previous minor?". Wired into the
`version_sync` CI job, so `scripts/local_ci.sh` picks it up from the workflow.
