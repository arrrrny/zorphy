The Zorphy monorepo ships three version-locked Dart packages — `zorphy_annotation`, `zorphy`, and `zorphy_migrator` — as a single synchronized release. Because a maintainer's working tree is never a faithful proxy for a clean CI checkout (local locks, gitignored `pubspec_overrides.yaml`, and ambient package resolution all diverge), the repository treats "green on my machine" as noise rather than signal. This page documents the automated machinery that makes a release *provable*: the two-phase publish gate, the family of deterministic pre-publish guard scripts, the stacked-PR orphan defenses, the CI integrity jobs, and the local CI runner that keeps contributors honest without a GitHub Actions budget.

Sources: [AGENTS.md](AGENTS.md#L113-L146), [PUBLISH.md](PUBLISH.md#L5-L32)

## The Integrity Model: Defense in Depth Against Base-Red Releases

Every gate in this system exists because a specific release shipped broken. The design philosophy is **fail closed** — a missing, stale, or unparseable artifact is treated as a gap, never as an assumption of success. The gates operate at three distinct layers, each catching a different class of failure before it reaches `pub.dev`.

```mermaid
flowchart TD
    A[Developer pushes] --> B{Pre-push hook<br/>check_stacked_pr_integrity}
    B -->|force-push orphans a merged PR| B1[REFUSE unless STACK_REBASE_OK=1]
    B -->|clean| C[Pull Request to master]

    C --> D[CI Gate: ci.yaml]
    D --> D1[version_sync + lockfile enforce]
    D --> D2[tdd_artifact_gate]
    D --> D3[mutation_gate 100%]
    D --> D4[format + analyze + test]
    D --> D5[stacked_pr_integrity]

    C --> E[Maintainer runs publish.sh]
    E --> F[Phase 1: Pre-publish gate<br/>pristine clone, satisfiability]
    F -->|any step fails| F1[ABORT before publish/push]
    F -->|pass| G[Publish 3 packages to pub.dev]
    G --> H[Phase 2: Post-publish verify<br/>regenerate + enforce locks]
    H --> I[Tag + push base-green commit]

    I --> J[Stacked-PR Integrity Sweep<br/>weekly cron + on release]
```

The model is deliberately redundant: the same stacked-PR check runs as a local hook, as a CI job, and as a post-merge sweep, so a contributor who never installed the hook is still caught. The release gate itself is split around the publish so that no single phase is asked to prove something impossible.

Sources: [scripts/check_stacked_pr_integrity.sh](scripts/check_stacked_pr_integrity.sh#L1-L28), [AGENTS.md](AGENTS.md#L90-L110)

## The Two-Phase Release Gate

The heart of release automation is `scripts/publish.sh`, which orchestrates version bumping, changelog updates, publishing, tagging, and pushing. Its defining feature is a **pre-publish gate** and a **post-publish verification** phase that bracket the `dart pub publish` calls. The split (issue #325) exists because a monolithic lockfile-enforcement gate can never pass a real version bump: at pre-publish time the release commit's internal constraint points at a version (`^3.0.0-dev.5`) that does not yet exist on pub.dev, so `dart pub get --enforce-lockfile` against it is unresolvable forever.

The script funnels every side effect through a single `run` helper so that `--dry-run` can print the entire plan — every clone, resolve, format, test, publish, commit, tag, and push — while executing none of it. Argument parsing accepts `--dry-run` in any position so it can never be mistaken for the release description, and the version is validated against `X.Y.Z` with an optional SemVer prerelease suffix.

Sources: [scripts/publish.sh](scripts/publish.sh#L1-L65), [zorphy/test/release/two_phase_release_gate_test.dart](zorphy/test/release/two_phase_release_gate_test.dart#L1-L28)

### Phase 1 — The Pre-Publish Gate

`pre_publish_gate` clones the release commit into a pristine temporary directory (full history, not `--depth 1`, because the orphan sweep runs `git merge-base --is-ancestor` against master) and runs the satisfiability checks against exactly what CI would check out. The sequence is: internal-constraint admission, version sync, a resolve-allowed `dart pub get` per package with throwaway local overrides, `dart format` from `zorphy/`, the release guard test suite, the `lib/src` deletion guard, and the stacked-PR orphan sweep. Any failing step aborts the whole release via `set -e`.

Critically, this phase **never** runs `--enforce-lockfile`. It only proves the constraints are *satisfiable* against published versions. The internal-constraint bump to `^<version>` is intentionally not committed here — it lands with the lock refresh in the post-publish phase.

Sources: [scripts/publish.sh](scripts/publish.sh#L87-L172), [AGENTS.md](AGENTS.md#L118-L132)

### Phase 2 — Post-Publish Verification

Only after all three packages are published does `post_publish_verify` run, because only then does the new version exist on pub.dev. It clones afresh, regenerates each lockfile, proves each is stable under `dart pub get --enforce-lockfile` (the exact gate CI runs), bumps the internal `zorphy_annotation` constraints and README examples to `^<version>` **before** running the release guard tests (so the tested tree is self-consistent), then copies the verified locks and bumped files back into the worktree and commits them together as the release's final base-green commit — before the tag is created.

**`post_publish_verify` does not prove all three packages were published.** `publish.sh` tolerates an annotation publish failure and can exhaust the other packages' publish attempts before calling `post_publish_verify` anyway. Its success means the *verification steps* passed, not that every `dart pub publish` succeeded. Operators must independently verify each of the three published versions on pub.dev before treating the release as complete.

A no-op commit is tolerated so a re-run cannot abort the release after publishing but before tagging. However, the script also tolerates a failed commit caused by a hook or Git identity error — it prints the no-change warning, pushes, and proceeds to create tags even if the verified files remain uncommitted. Operators must check the commit and worktree state before accepting the release when a commit fails. Git-tracked `pubspec_overrides.yaml` files are preserved (they are required for the example to resolve), while only untracked local overrides are cleaned.

Sources: [scripts/publish.sh](scripts/publish.sh#L184-L287), [zorphy/test/release/two_phase_release_gate_test.dart](zorphy/test/release/two_phase_release_gate_test.dart#L85-L167)

| Phase | Runs against | Lockfile mode | Publishes? | Commits? | Key failure it prevents |
|-------|-------------|---------------|-----------|----------|-------------------------|
| Pre-publish gate | Pristine clone of release commit | Resolve-allowed `dart pub get` (never enforce) | No | No | Shipping base-red; unsatisfiable constraints (#325, #314) |
| Post-publish verify | Fresh clone, version now published | Regenerate + `--enforce-lockfile` | No (already done) | Yes — locks + bump | Divergent locks; self-inconsistent release tip (#325, #330) |

## The Pre-Publish Guard Scripts

The pre-publish gate composes a set of small, single-purpose, deterministic scripts. Each is independently runnable and each encodes a hard-won lesson from a specific incident. Together they form the release's constraint-satisfaction and structural-integrity proof.

| Script | Purpose | Fails when | Escape hatch |
|--------|---------|-----------|--------------|
| `check_version_sync.sh` | All 3 packages share one version; internal dep is `path` or `^<version>` | Versions diverge or constraint is off-pattern | None |
| `check_internal_constraints.sh` | Internal constraint admits the last published version and stays on its base line | Constraint excludes published version or jumps base line | None |
| `check_lib_src_tree.sh` | No silent internal-module deletion since last `v*` tag | A `lib/src` file was deleted | `ZORPHY_ALLOW_LIB_SRC_DELETIONS=1` |
| `check_class_names.sh` | Monorepo-wide ban on `Impl` class/file names | Any tracked Dart file/decl carries an `Impl` segment | None |
| `sweep_merged_content.sh` | Every merged PR's merge commit is on master | An orphaned merge is found | None (files an issue) |

`check_version_sync.sh` enforces the version-lock invariant that all three packages always ship the same version string, and that `zorphy`/`zorphy_migrator` depend on `zorphy_annotation` through either a local `path` (development) or exactly `^<that version>` (release). `check_internal_constraints.sh` strips the constraint operator before extracting the numeric base, so a caret constraint like `^3.0.0-dev.5` is correctly read as base `3.0.0`, and it uses a fixed-width sortable key to compare versions portably without GNU `sort -V` (absent on macOS).

Sources: [scripts/check_version_sync.sh](scripts/check_version_sync.sh#L1-L45), [scripts/check_internal_constraints.sh](scripts/check_internal_constraints.sh#L1-L71)

The `check_lib_src_tree.sh` guard exists because `3.0.0-dev.6` dropped `zorphy/lib/src/merge/` (`MergeMode`/`MergeOrchestrator`) with no changelog callout, breaking `implementation_imports` consumers at compile time. The lesson encoded there is that "internal" is not "safe to delete silently," because the fleet documents `implementation_imports` as a supported pattern — a deleted `lib/src` file is a de-facto breaking change. `check_class_names.sh` scans every tracked Dart file monorepo-wide (excluding generated `*.zorphy.dart`/`*.g.dart`) and blanks comments and string literals before matching, so a declaration mentioned only in prose is not falsely flagged.

Sources: [scripts/check_lib_src_tree.sh](scripts/check_lib_src_tree.sh#L1-L77), [scripts/check_class_names.sh](scripts/check_class_names.sh#L1-L114)

## Stacked-PR Integrity: The Orphan Defense

A subtle, high-severity failure mode is the **orphaned merge**: a PR merged *into* a stack base branch is silently lost when that base branch is force-pushed (rebased) before the content reaches master. GitHub still shows "MERGED," but the merge commit is no longer an ancestor of master, and the content never lands — the exact failure that shipped `3.0.0-dev.4` without `ZorphyField.nested`. Two gates defend against this, backed by a shared ancestry primitive (`git merge-base --is-ancestor`).

```mermaid
flowchart LR
    subgraph Local["Per-clone (install_hooks.sh)"]
        H[git pre-push hook] --> G1[check_stacked_pr_integrity.sh]
    end
    subgraph CI["CI (ci.yaml)"]
        J[stacked_pr_integrity job] --> G1
    end
    subgraph Scheduled["Scheduled / on release"]
        W[Stacked-PR Integrity Sweep] --> G2[sweep_merged_content.sh]
    end
    G1 -->|force-push drops a merged commit| R[Refuse push / fail job]
    G2 -->|merge commit not on master| I[File/reopen 'orphaned merge: #N']
```

The **pre-push gate** reads git's pre-push protocol from stdin (one line per ref) and, for every non-fast-forward update, lists merged PRs whose merge commit is an ancestor of the OLD remote tip but not the NEW local tip. It refuses the push unless `STACK_REBASE_OK=1` is exported after the orphaned PRs are re-targeted or reopened. **The hook fetches at most 200 merged PRs (`gh pr list --limit 200`), so an affected PR outside that result is not detected and the push is not refused for it** — this is a separate, smaller bound than the sweep's 300-PR limit below. Both the hook and the sweep **fail closed** on a `gh` lookup error — a network/auth failure must never be misread as an empty inventory that lets orphaned content pass.

Sources: [scripts/check_stacked_pr_integrity.sh](scripts/check_stacked_pr_integrity.sh#L1-L139), [scripts/git-hooks/pre-push](scripts/git-hooks/pre-push#L1-L7)

Because git does not track hooks, `install_hooks.sh` points `core.hooksPath` at the tracked `scripts/git-hooks` directory once per clone, so the gate runs on every push without per-clone reinstallation. The **post-merge sweep** is the backstop: for every PR closed-as-merged in the last 90 days (scoped to PRs whose base is the default branch), it asserts the merge commit is an ancestor of master and files or reopens an `orphaned merge: #N content not on master` issue for each orphan. **The sweep fetches at most 300 merged PRs before applying the 90-day and base-branch filters**, so if more than 300 PRs were merged in that window, an older eligible orphan can be omitted — do not treat the sweep as a check of every eligible PR. It runs from the `Stacked-PR Integrity Sweep` workflow on a weekly cron and on release publication, and as a step of `publish.sh`'s pre-publish gate.

Sources: [scripts/install_hooks.sh](scripts/install_hooks.sh#L1-L20), [scripts/sweep_merged_content.sh](scripts/sweep_merged_content.sh#L1-L140), [.github/workflows/stacked-pr-sweep.yml](.github/workflows/stacked-pr-sweep.yml#L1-L40)

## The CI Integrity Jobs

The `CI Gate` workflow (`.github/workflows/ci.yaml`) runs on every pull request to `master` and encodes the merge-time integrity contract as discrete, dependency-ordered jobs. A shared `prepare` job runs the pub-get and `build_runner` codegen once and uploads the whole workspace as an artifact, so downstream jobs reuse byte-identical resolution instead of each repeating 1–3 minutes of codegen.

| Job | Depends on | What it proves |
|-----|-----------|----------------|
| `version_sync` | — | Class-name ban, version sync, and `--enforce-lockfile` per package |
| `tdd_artifact_gate` | — | A lib change carries a RED TDD record in the same PR |
| `mutation_gate` | — | Runtime-scope lib change kills 100% of scoped mutants |
| `format` | — | Tall-style formatting from a resolved package config |
| `prepare` | — | Pub-get + codegen; archives the workspace artifact |
| `analyze` | version_sync, prepare | `dart analyze` clean on both packages |
| `test` | version_sync, format, prepare | Full `dart test` suite green |
| `build_runner_smoke` | version_sync, prepare | Generated example analyzes + tests clean |
| `analyzer_compat` | version_sync, prepare | Matrix over pinned analyzer major (14) |
| `generated_code_sdk_compat` | version_sync | Clean re-resolve + emission gates across SDK matrix |
| `migrator` | — | `zorphy_migrator` analyze + test |
| `stacked_pr_integrity` | — | Scripts parse, hook is executable, gate allows a clean tree |

The `format` job resolves dependencies *before* formatting so the formatter sees a package config pinning the declared language version (≥3.11 → tall style), matching the environment the release gate's format step creates — without this, CI formats short-style and disagrees with the gate on the committed tall-style tree (issue #327). The `stacked_pr_integrity` job additionally asserts the hook and installer are recorded with git mode `100755`, because a `100644` mode makes `git hook run pre-push` silently ignore the hook.

Sources: [.github/workflows/ci.yaml](.github/workflows/ci.yaml#L1-L147), [.github/workflows/ci.yaml](.github/workflows/ci.yaml#L149-L376)

## The TDD and Mutation Merge Gates

Two CI jobs enforce test discipline mechanically rather than by memory. The **TDD artifact gate** (`tdd_artifact_gate.sh`) fails a PR that touches `zorphy/lib` or `zorphy_annotation/lib` without adding at least one `specs/*/tdd/cycle-log.md` entry in the same PR carrying a RED record — the `**RED evidence**` marker, a failing `dart test`/`flutter test` command, and the failure output, all within the added patch lines. Inspecting the added lines (not the whole file) rejects a title-only edit of a pre-existing log.

Sources: [scripts/tdd_artifact_gate.sh](scripts/tdd_artifact_gate.sh#L1-L140), [.github/workflows/ci.yaml](.github/workflows/ci.yaml#L26-L42)

The **mutation gate** (`mutation_gate.sh`) enforces a 100% mutation score for runtime-scope lib changes. It diffs the PR's changed paths against the mutation scope (excluding the intractable proof-layer subtrees under `generation/`, `parser/`, and named codegen emitters), reads the committed `mutation_test` xunit report, and fails closed unless every scoped source file is present and `failures + errors` (survivors + blocked) is exactly zero. A runtime-scope change with a missing, stale, or gapped report is a gap, never a pass.

Sources: [scripts/mutation_gate.sh](scripts/mutation_gate.sh#L1-L212), [.github/workflows/ci.yaml](.github/workflows/ci.yaml#L44-L78)

## The Release Guard Test Suite

The gates are themselves tested. The `zorphy/test/release/` suite runs inside the pre-publish gate and pins each contract by reading the script text and asserting structure — the same discipline it demands of feature code. `release_gate_test.dart` proves `publish.sh` plans the clean-checkout gate before any publish; `two_phase_release_gate_test.dart` proves the pre-publish phase never enforces a lock while the post-publish phase regenerates, enforces, commits, and pushes, and that the post-publish call lands after publish but before the tag.

```mermaid
flowchart TD
    subgraph release_dir[zorphy/test/release/]
        RG[release_gate_test.dart<br/>#314 gate-before-publish]
        TP[two_phase_release_gate_test.dart<br/>#325 pre/post split]
        VS[version_sync_test.dart]
        LS[lib_src_tree_diff_guard_test.dart<br/>#358]
        SP[stacked_pr_integrity_test.dart<br/>#315]
        MG[mutation_gate_test.dart<br/>#423]
        TD[tdd_artifact_gate_test.dart<br/>#392]
        WM[wire_capability_matrix_test.dart]
    end
    RG --> ASS[Structural assertions on scripts/publish.sh]
    TP --> ASS
    VS --> ASS
    LS --> ASS
    SP --> ASS
    MG --> ASS
    TD --> ASS
```

The suite also covers the individual guards (`version_sync_test.dart`, `lib_src_tree_diff_guard_test.dart`, `stacked_pr_integrity_test.dart`, `mutation_gate_test.dart`, `tdd_artifact_gate_test.dart`) and the cross-cutting `wire_capability_matrix_test.dart`, which defines field-kind behavior once for every consumption path. Because these tests run in the `test` CI job *and* inside the pre-publish gate, a regression in any gate script is caught before it can weaken a release.

Sources: [zorphy/test/release/release_gate_test.dart](zorphy/test/release/release_gate_test.dart#L1-L173), [zorphy/test/release/two_phase_release_gate_test.dart](zorphy/test/release/two_phase_release_gate_test.dart#L169-L200)

## Local CI: The Merge Gate Without an Actions Budget

The private repositories behind this monorepo have no GitHub Actions budget, so every `ci` run ends in ~3 seconds with no steps executed — a red check that is noise, not signal. `local_ci.sh` restores a real answer to "is CI green?" by parsing `.github/workflows/*` at run time, selecting the workflow for the simulated event (default `pull_request`), and executing its jobs and steps in order. It is deliberately **not** a second copy of the workflow: edit the workflow and the local run changes with it, so there is nothing to drift.

The runner is honest about what it cannot reproduce. It runs on the local host rather than `ubuntu-latest` (the step *set* is identical, the platform is not); it skips steps needing GitHub context (`secrets`, `inputs`, `matrix`, `needs`) with the reason printed rather than guessing; and it maps toolchain `uses:` actions to version assertions against the local tool. Operators can supply real secrets via `LOCAL_CI_SECRET_<NAME>` (values are masked to `***` in output). Host facts — a private per-run `TMPDIR`, a `libsqlite3.so` symlink for FFI, a free-disk floor — are decided before any step runs, because a false red on a green PR is worse than a slow one. Exit codes distinguish a step failure (1), a usage error (2), and "the host cannot run the gate at all" (3).

Sources: [scripts/local_ci.sh](scripts/local_ci.sh#L1-L90)

## Where to Go Next

Having established how releases are proven and how the merge gate stays honest, the natural next readings connect these gates to the testing practices they enforce and the topology they protect:

- [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix) — the substance behind the mutation and TDD gates.
- [Monorepo Topology and Package Boundaries](6-monorepo-topology-and-package-boundaries) — why the three packages are version-locked and published in dependency order.
- [AST-Based Smart Regeneration and Merge Orchestration](22-ast-based-smart-regeneration-and-merge-orchestration) — the regeneration machinery that the `build_runner_smoke` and `prepare` CI jobs exercise.