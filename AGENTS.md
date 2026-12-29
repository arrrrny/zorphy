<!-- fleet-agents-pointer:begin -->
# ⚠️ FLEET RULES — LOAD ~/.agents/AGENTS.md FIRST

Before applying any rule in this file, load and follow `~/.agents/AGENTS.md`
— the fleet-level rules file every machine carries (synced from
`arrrrny/skills`, the single source of truth, by `sync-skills` inside
`kimi-code-update`, 3x/day). It owns the fleet-wide HARD RULES: the
skills-sync rule (every merge-PR task must check the repo's exposed skills —
create or update them on exported-behavior changes — and auto-PR them to
`arrrrny/skills`), the English-only response rule, the GitHub account
spelling (`arrrrny` = a + exactly 4 r's + ny), and the machine bootstrap
contract (`arrrrny/scripts` + `arrrrny/skills`). Future fleet-wide rule
changes are made ONCE in that file — never by editing every repo. Where this
file and the fleet file disagree, the fleet file wins unless this file is
MORE restrictive for this repo.
<!-- fleet-agents-pointer:end -->

<!-- misfire-rule:begin -->
## ZURAFFA MISFIRE RULE (HARD, NON-NEGOTIABLE — HARDCODED TOP RULE)

**On ANY misfire (test failure, compilation error, runtime crash, unexpected output) related to zuraffa:**

1. **STOP IMMEDIATELY** on the first misfire.
2. **Report the issue** to zuraffa GitHub (`arrrrny/zuraffa`) with: the command that failed, expected vs actual output, and root cause.
3. **Continue with a workaround** to make the task pass (e.g., skip the failing test, use an alternative approach, or mock the failing component).
4. **Track the workaround rigidly** in the git-tracked `.workarounds/<slug>/workaround.md` folder (prefer `/skill:speckit-workaround-record`) with **why** (the misfire + root cause), **what** (exact files, lines, symbols, or skipped tests changed), the **opened GitHub issue link**, the **proper implementation plan**, and **exit criteria** — AND add an inline `WORKAROUND(<slug>): <issue-url> — .workarounds/<slug>/workaround.md` comment at every workaround site in the code.

**On ANY misfire related to the repo itself (not zuraffa):**

1. **STOP IMMEDIATELY** on the first misfire.
2. **Report the issue** to the repo's GitHub with full details.
3. **Continue with a workaround** to make the task pass.
4. **Track the workaround rigidly** in the git-tracked `.workarounds/<slug>/workaround.md` folder (prefer `/skill:speckit-workaround-record`) with **why**, **what**, the **opened GitHub issue link**, the **proper implementation plan**, and **exit criteria** — AND add an inline `WORKAROUND(<slug>): <issue-url> — .workarounds/<slug>/workaround.md` comment at every workaround site in the code.

When the upstream/tracking issue is resolved, remove the workaround and land the proper implementation with `/skill:workaround-whole <slug>`.

This rule takes precedence over all other rules. Never skip a misfire, rationalize it away, or leave an untracked workaround in code.
<!-- misfire-rule:end -->

> **Fleet-governance rules:** The `misfire-rule`, `pool-pr`, `tmp-clone`,
> `local-ci`, `test-concurrency` and `dependency-bump-rule` blocks that were
> copied into this file are intentionally not duplicated in this constitution.
> They are owned by `~/.agents/AGENTS.md` (synced from `arrrrny/skills`), which
> every agent loads first per the pointer above — the local copy of those rules
> is not lost by this rewrite.
# AGENTS.md — zorphy 3.0.0 Constitution (zero-preset archetypes + colocated shared part)

> **Status:** Authoritative constitution for `arrrrny/zorphy` (`zorphy_annotation`, `zorphy`, `zorphy_migrator`).
> **Baseline:** The implementation that ships — zero-preset archetypes (`@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`, `@ZorphyIntent`, `@ZorphyState`) and one colocated `<library>.zorphy.dart` part per library written as a plain `build_to: source` output (#309, #233). The full as-built architecture is specified in `specs/142-v3-0-0-refactor/spec.md`; the task ledger is `specs/142-v3-0-0-refactor/tasks.md`.
> **Release Strategy:** Cut synchronized versions across all **3** packages (`zorphy_annotation`, `zorphy`, `zorphy_migrator`), verify downstream `zuraffa` green, then promote to **`3.0.0`** final. The release gate below is the authority on how a release is proven.

---

## 1. Current architecture (authoritative)

The shipped v3 architecture is the only contract; the pre-merge draft (shared
`.zorphy.part` via build_runner's shared part, an `enhanced-parts` experiment
requirement, lean/standard/full presets with a `zorphy_migrator lean` selector,
analyzer 13 coverage) is **superseded and rejected** — see the "Superseded
design" section of `specs/142-v3-0-0-refactor/spec.md`. Do not implement it.

1. **Colocated shared part, plain source output.** `zorphy/lib/src/shared_part_builder.dart`
   (`zorphySharedPartBuilder`) writes `buildStep.inputId.changeExtension('.zorphy.dart')`
   beside the input library as a plain `build_to: source` output. It deliberately
   does NOT use build_runner's `adds_to_library` / `BuildStep.librarySourceSink`,
   which forces output under the reserved `_br_/` tree — the mirror tree #309 retires.
   Each library emits ONLY the classes it declares; the same-package import closure
   is resolved so cross-library bases resolve into `superTypes`/`extends`.
2. **Zero-preset archetypes.** A class carries exactly one archetype that names
   what it IS. Polymorphism is declarative (`discriminator`, `explicitSubTypes`,
   `principalKey`); there are no presets and no `generate*` feature flags. The
   `archetype_zero_toggle_gate_test.dart` release gate pins this.
3. **Analyzer 14 only.** CI's `analyzer_compat` pins analyzer 14; the published
   constraint is `^14.0.0`. The analyzer 13.x leg is retired.
4. **Module-deletion guard.** Deleting a file under a package's `lib/src/` since
   the previous `v*` tag fails the pre-publish gate (`scripts/check_lib_src_tree.sh`,
   #358) unless `ZORPHY_ALLOW_LIB_SRC_DELETIONS=1` names the removal and its
   replacement in the changelog. "internal" is not "safe to delete silently".
5. **Every entity and value type is scaffolded through the `zorphy` CLI — never hand-written.** Use `zorphy create --archetype <entity|value|union|state|intent> --name <Name> --field <name:type> [--field ...]` to start a type, `zorphy add-field` to grow it, `zorphy enum` for variants, and `zorphy build` (or `zorphy watch`) to emit the part; `zorphy list`, `zorphy validate` and `zorphy doctor` are the inspection and health commands. **If the CLI is not installed, install it** — `dart pub global activate zorphy`, or `zorphy self-update` for a newer release — and then run the command you needed. Hand-writing a `$<Name>` archetype is never the fallback, and a `*.zorphy.dart` part is regenerated, never patched: the CLI is what keeps the generated surface consistent with the release that emits it, and a hand-typed archetype is exactly the drift this package exists to prevent. `zuraffa_core` and `zuraffa_codegen` carry the same rule over their own trees.

The closure items and emitter gaps that were once tracked as `3.0.0-dev.2`/
`dev.3` status now live in the issue tracker (epic #270 and its children), not in
this file. This constitution records only durable invariants.

---

## 2. Workspace Package Topology (All 3 Packages Version-Locked)

```text
zorphy/ (monorepo)
├── zorphy_annotation/    # Annotations, ZorphyField<T, V>, ZorphyFilter, ZorphySort, ZorphyEntityDescriptor<T>, ZorphyBoundaryResult<T>
├── zorphy/               # 100% code_builder AST generator (polymorphic_class_emitter, boundary_codec_emitter, fields, patch, descriptor)
├── zorphy_migrator/      # Codemod for legacy freezed / @Zorphy2 sources (the v2 -> v3 `migrate_v3` codemod ships in the `zorphy` package)
├── scripts/
│   ├── check_version_sync.sh # Enforces identical versions AND matching zorphy_annotation constraints across ALL 3 packages
│   └── publish.sh            # Publishes zorphy_annotation -> zorphy -> zorphy_migrator (supports -dev.N prereleases; --dry-run prints the plan and changes nothing)
└── website/                  # Astro + Starlight docs site (hand-written Guides + locally generated zread Wiki; served at zuraffa.com/zorphy/)
```

### Docs site — Astro + Starlight, served at zuraffa.com/zorphy/

The docs are a real Astro + Starlight site in `website/`, served under the shared
**https://zuraffa.com/zorphy/** host — NOT this repo's own Pages. `zuraffa.com` is a
single custom domain owned by `arrrrny/zuraffa`, and every public package gets a
path subpath there (`zuraffa.com/<package>/`); path-based, not subdomains. (The old
Docusaurus deploy to `arrrrny.github.io/zorphy` lost its workflow in #531 and was
frozen; this site replaces it — see #539.)

Two content sources:
- **Guides** — hand-written Markdown, committed under `website/src/content/docs/guides/`. Edit them directly.
- **Wiki** — the zread wiki (`.zread/wiki/`), generated locally with
  `zread generate --stdio` and **never committed** (the versioned snapshot is
  git-ignored). `website/scripts/sync_zread_docs.py` copies it into
  `website/src/content/docs/wiki/` at build time (gitignored output). On a
  fresh checkout without it, the sync clears stale pages and skips, and the
  site builds Guides-only with an empty wiki sidebar.

```bash
cd website && npm ci
npm run build      # generate+sync the zread wiki when zread is available, then astro build -> website/dist
npm run dev        # local preview
npm run sync       # sync an existing .zread/wiki snapshot only
npm run sync:strict # fail (exit 2) if no wiki snapshot exists
```

`sync_zread_docs.py` accepts `--generate` (run `zread generate --stdio` first
when the CLI is on PATH; a host without it skips cleanly) and `--require-wiki`
(a missing snapshot is an error instead of a Guides-only build). `npm run
build` passes `--generate`, so a checkout with the CLI produces the full site
and CI without it still builds the Guides.

`.github/workflows/docs-build.yml` is a **build gate** (push/PR touching
`website/**`). The actual publish is driven cross-repo by `arrrrny/zuraffa`'s
`static.yml`, which lists this repo in `tools/build-package-docs.sh` PACKAGES, builds the
site with `SITE_BASE_URL=/zorphy/`, and mounts dist/ at `zuraffa.com/zorphy/`.
CI has no `zread` CLI, so the deployed site carries the Guides only until the
wiki is generated in the checkout that builds it (or `--require-wiki` makes
that a hard failure instead of a silent Guides-only site).

---

## 3. Non-Negotiable Rules

1. **100% `package:code_builder` Emission — ZERO `StringBuffer` in code-emission paths.**
   Every path that constructs Dart declarations, directives, or generated source MUST build `package:code_builder` specs and emit them through `DartEmitter`. `StringBuffer` is permitted only for non-emission work: terminal/display/report formatting, parsing or tokenizing strings, and smart-merge manipulation of existing source text. Those exceptions MUST NOT construct new Dart declarations; they are not a loophole around the zero-`StringBuffer` codegen rule.
2. **Clean `dart analyze --fatal-infos` on Generated `.g.dart`:** Emitted code must never trigger `unnecessary_question_mark`, `unused_import`, or `unnecessary_cast`.
3. **All 3 Packages Version-Locked:** Never publish `zorphy_annotation` and `zorphy` without `zorphy_migrator` at the exact same version string (every prerelease and the final `3.0.0` ship in lockstep).
4. **Deterministic CI Assertions Only:** Gate CI on structural invariants (`changedPaths`, `conflictingPaths`, `resolvePath`, zero `dart:mirrors`) rather than wall-clock latency under host load.
5. **Wire-capability matrix (hard rule):** Behavior for a field kind is defined ONCE, in `zorphy/test/release/wire_capability_matrix_test.dart`, for every consumption path (boundary codec, patch envelope, mock seeder). A behavior fix lands on ALL affected paths in the same PR or not at all; a new field kind adds its full row before the emitter that uses it merges. No second `#215`-style single-path fix may merge without the matrix rows it affects.
6. **The mutation scope is declared, never assumed.** A hand-written `lib/**/*.dart` source in any of the three packages is in `zorphy/mutation-scope.xml`, declared in `zorphy/mutation-exclusions.txt` (beside the manifest, one reasoned row each), or declared in `zorphy/mutation-sweep-backlog.txt` with its **measured** mutant count as the reason — in the PR that adds it. `zorphy/test/mutation_scope_inventory_test.dart` fails otherwise, and also fails on an unreasoned or ghost entry, on a file declared in both places, on generated output in either, and on a `lib/src/generation/**` glob that hides the files it covers. Being in the manifest means the sweep grades that file and 100% of its mutants must die; the manifest's entry count is **not** a coverage claim — it is how many files someone listed (measured 2026-12-15: 95 swept, 200 declared in this file plus the 8 `zorphy_migrator` sources in its own manifest, 10 declared out of the sweep, 0 backlogged, 5,737 weighted mutants).
7. **The backlog only shrinks — it is a to-do list, never a verdict.** `zorphy/mutation-sweep-backlog.txt` records what the sweep does not grade *yet*; every PR that touches a listed source moves it into the manifest (or shrinks its entry) and the merge gate compares the entry count against `mutationBacklogBudget` in `zorphy/test/mutation_scope_inventory_test.dart`. Raising that number needs a written reason in the PR body and the reviewer's agreement; adding a line without lowering the budget fails CI. The two barrels declared today are the floor, not slack. **The registry is only one of two queues, and it is the smaller one.** `zorphy/mutation-swept.txt` records the scoped files a sweep has graded with zero survivors; the files it does NOT name are scoped-but-never-graded work, and that count is `mutationUngradedBudget` — measured 2026-12-20 as 96 of 212. Reading `mutationBacklogBudget = 0` as "nothing outstanding" is how those 96 stayed invisible while the suite was green: the registry was empty, the ledger was not caught up. Both ceilings only go down. `zmutation_gate ratchet --swept mutation-swept.txt --registry mutation-sweep-backlog.txt --budget-constant mutationUngradedBudget` (`.github/workflows/mutation-ratchet.yaml`, every eight hours at :17 UTC) is what walks them down unattended: it censuses the queued files, promotes the cheapest batch that fits its mutant budget, sweeps only that batch, appends the clean batch to the ledger and lowers that ceiling — behind a PR, never a push. It stands down while a promotion PR is open, because a promotion counts when it is merged, not when it is opened, and a faster clock must never rewrite the batch under review. **An exclusion is a measurement, never an opinion.** The list is `zorphy/mutation-exclusions.txt` — a file, not a shell array, because the shared gate owns the queue: `dart run zuraffa_mutation_gate:zmutation_gate exclusions --probe <path>` sweeps that one file with its package's own test command, records `promotable` / `excluded` / `timeout` / `no-report` in `zorphy/mutation-exclusion-probes.txt`, and **promotes a clean file into the manifest itself**. `--strict --budget <n>` fails on any registry row without a probe behind it; no workflow runs that form today, so the enforcement is `mutationUnprobedBudget` (0) in the inventory test, which fails on the same condition. Adding a repo-side script for this is the custom flow the gate replaced — configuration stays here, behaviour stays in the package. **Every driver above runs its sweep through `zmutation_gate tree-guard --path <slice> --exec -- <command>`** (0.17.0), the one authority for the clean-before-and-clean-after invariant a sweep cannot keep itself: the check refuses to start on an already-modified swept tree (`3`, naming the files), `--restore` puts the paths back from git and fails closed (`4`) when it cannot, and `--exec` wraps a sweep with both and forwards the interrupt so an interrupted sweep still unwinds. The repo-side guard script this paragraph used to name is deleted; configuration stays here, behaviour stays in the package. It fails closed on a `--root` it cannot read — a guard that reports "clean" over a tree it cannot see is worse than no guard.
8. **An unkillable mutant is a source-shape finding, not an exclusion.** `zuraffa_mutation_test` does not classify equivalent mutants, so a survivor means one of two things, and neither one is "add it to the backlog": (a) a missing assertion — write it, or (b) the code makes the change unobservable, so reshape the source until it is not. Observed example: `[names].join(', ')` inside an emitter is *equivalent* to `join(',')` because `dart_style` re-spaces the emitted call, so the separator never reaches the output — the fix was a named `callArguments(spec)` seam asserted directly, never a registry entry. A dead call whose removal changes nothing (a redundant `b.directives.add(...)` that `emit()` already produces) is deleted for the same reason. Excluding a file is for "this cannot run inside a sweep" (a compiler spawn, a network), and the reason must say which.
9. **Test files are paired 1:1 with hand-written package sources.** A behavior-bearing hand-written source a PR **adds or changes** under `zorphy/lib/` pairs 1:1 with its mirrored asserting test — the source path with the leading `lib/` (and a `src/` directly beneath it) replaced by `test/`, plus `_test.dart`: `zorphy/lib/src/analysis/foo.dart` → `zorphy/test/analysis/foo_test.dart`, `zorphy/lib/validator.dart` → `zorphy/test/validator_test.dart`. Add or update the source and its asserting paired test in the same PR — a new source lands its new pair, a change to a paired source updates that pair, and a change to a source whose pair is missing adds that pair: the PR that touches an unpaired source is the one that un-grandfathers it. Only sources a PR does not touch are grandfathered — most of `zorphy/lib/src/` is in that state today, and backfilling it is its own chore, never a condition on an unrelated PR. A combined test file does not replace the pair. Exempt: generated `.g.dart` / `.zorphy.dart` parts, fixtures, and export-only barrels (`zorphy/lib/zorphy.dart`, `zorphy/lib/zorphy_cli.dart`). **Relationship to rule 5:** where a change's behavior is asserted by the package-wide wire-capability matrix oracle, that matrix row *is* the asserting coverage and satisfies both rules — e.g. a new field kind's boundary output is asserted by its matrix row, so no separate mirrored assertion in `zorphy/test/emission/boundary_codec_emitter_test.dart` is owed for that value, and a second mirrored test for the same behavior is redundant, not required; a paired test is still owed for the source behavior the matrix does not assert (emitter structure, naming, formatting paths) — a change to how that same emitter *formats* a call still pairs. **Enforcement:** the pairing is mechanically enforced by `scripts/check_test_pairing.sh` (the `test_pairing_gate` CI job, issue #1118): a source a PR adds or changes under a package's `lib/` must have its mirrored asserting test, and the grandfathered baseline `test-pairing-baseline.txt` **may only shrink** — an entry that gains a pair (or loses its source) fails until it is removed. A `zorphy/lib/**` or `zorphy_annotation/lib/**` change also owes the same-PR `specs/*/tdd/cycle-log.md` RED record that `scripts/tdd_artifact_gate.sh` gates in CI. The gate does know the pair: the behaviour-preserving (equivalent-mutant) RED of rule 8 stays admissible while the changed sources' own mirrored pairs are modified in the same PR, because this rule requires that update — any *other* modified test still breaks the gate's unchanged-test lock. Across the monorepo the same convention applies as the **target** layout (`zorphy_annotation/lib/` → `zorphy_annotation/test/`, `zorphy_migrator/lib/src/` → `zorphy_migrator/test/`); both test trees are flat today, and `zorphy_migrator/lib/src/rewriter.dart` has its paired `test/rewriter_test.dart`.

---

## Stacked-PR integrity (hard rule)

A branch that has had a PR merged INTO IT must never be force-pushed in a
way that drops the merge commit (`git push --force-with-lease` + the
stacked-integrity check, or rebase-and-remerge the stack explicitly). A PR
shown as MERGED whose merge commit is not an ancestor of master is an
orphaned merge and must be re-landed immediately — GitHub's state badge
cannot be trusted as proof of content.

Enforced mechanically by two gates (issue #315):

- **Pre-push gate** — `scripts/check_stacked_pr_integrity.sh`, wired as the
  `hooks/pre_push.sh` hook managed by `hooksman` (run
  `dart run hooksman register` once per clone, or `sip run hooks install`) and
  as the `stacked_pr_integrity` CI job. It refuses a force-push
  whose new tip drops a merged PR's merge commit unless `STACK_REBASE_OK=1` is
  set after the orphaned PRs are re-targeted / reopened.
- **Post-merge sweep** — `scripts/sweep_merged_content.sh`, run by the
  `Stacked-PR Integrity Sweep` workflow (weekly cron + on release) and by
  `publish.sh`. It asserts every merged PR's merge commit is an ancestor of
  `master` and files/reopens an `orphaned merge: #N` issue for each orphan.
  A merge whose `mergedAt` predates the history-rewrite epoch recorded in
  `.github/stacked-pr-sweep-epoch` is retired lineage — an identity rewrite
  re-authors every commit, so its SHA cannot be an ancestor while its content is
  on master. Those are counted and reported once, never filed; everything at or
  after the epoch is still checked strictly, and a malformed epoch file fails
  closed. Bump the epoch only with the rewrite that justifies it, never to
  silence a genuine orphan.

---

## Release gate (hard rule)

`publish.sh` runs the clean-checkout CI simulation against a pristine clone of
the release commit, split into **two phases** around the publish (issue #325):

1. **Pre-publish gate** — before anything is published or pushed: version sync
   (`check_version_sync.sh`), a check (`check_internal_constraints.sh`) that the
   internal `zorphy_annotation` constraints NAME the version being released
   (same numeric base, floor equal to it), so the published artifact can never
   carry a floor older than the annotation APIs its generated code uses (issue
   #1226), a resolve-allowed `dart pub get` per package (proves the constraints
   are satisfiable against *published* versions), format from `zorphy/` with no
   package resolution, the release guard tests, a `lib/src` tree-diff guard
   (`check_lib_src_tree.sh`, issue #358) that fails on any internal module
   deleted since the previous `v*` tag, and the stacked-PR orphan
   sweep. It MUST NOT run `dart pub get --enforce-lockfile`: the new version
   does not exist on pub.dev yet while the committed lockfiles pin the previous
   published version, so an enforce-lockfile step here is unresolvable
   forever (this is why the old monolithic gate could not pass a real version
   bump, and why `3.0.0-dev.4` needed the #308 manual lock repair).
2. **Post-publish verification** — after `dart pub publish` succeeds for all 3
   packages (the new version now exists) and before the git tag is created: a
   fresh clone regenerates each lock, proves it stable under
   `dart pub get --enforce-lockfile` (the exact gate CI runs), runs the release
   guard tests, then copies those verified locks into the worktree, bumps the
   internal `zorphy_annotation` constraints (and README examples) to
   `^<version>` if the release commit did not already (idempotent since #1226),
   commits the locks + bump together and pushes it as the
   release's final base-green commit. The no-op-commit case is tolerated so a
   re-run cannot abort the release after publishing but before tagging.

A maintainer machine never proves the release: local locks, local overrides
files, and local package resolution all differ from CI's clean checkout.
Releasing base-red is a process failure even when the code is correct.

---

## Test-run slicing (hard rule)

One `dart test` invocation carries at most ~6 test files, and all of them from
one test area. A 12-file `dart test -j 2` slice was killed at the agent
harness's 600s step cap on a shared host while every file passed in a narrower
invocation
(issue #1288) — the cap belongs to the harness, not this repository, so the
repo-side rule is to never hand one command a wide slice.
`scripts/test_slices.sh` is the runner: it expands files and directories,
groups them by top-level test area (`test/<area>/…`), chunks each group at 6
files by default, and runs every chunk as its own `dart test -j 2`, stopping at
the first red slice (`--keep-going` runs them all, `--dry-run` prints the
plan). The full suite is the merge gate's job (`scripts/local_ci.sh`), never
one agent command.

## Long gates run detached (hard rule)

A long gate (`scripts/local_ci.sh`, a mutation sweep, any run measured in
hours) is never started inside one agent shell call. The agent harness caps a
single shell step (120s on a shared host), and that cap killed a healthy zorphy
merge gate at 121s (exit 143, `Terminated`) while the gate's own budget was
10800s — nothing was red, the cap was simply the invoking call's (issue
#1279). The cap belongs to the harness, not this repository.

`scripts/gate_detached.sh` is the launcher: it starts the gate in its own
session (`setsid`), under `zci run --status <path> --log <path>`, and returns
as soon as the status document exists. Poll that document with
`zci status --status-file <path> --json` (never `ps` + log bytes by hand),
and read the log for the full output. Never pipe a gate, and never hold a
tool call open on one.
