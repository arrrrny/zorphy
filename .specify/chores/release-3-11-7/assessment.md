# Chore Assessment: publish zorphy 3.11.7 (carries the #1372 emitter fix)

- **Slug**: release-3-11-7
- **Created**: 2026-12-27T12:30:00Z
- **Source**: https://github.com/arrrrny/zorphy/issues/1374
- **Verdict**: in scope
- **Size**: medium

## Report (verbatim or summarized)

Issue #1374 (chore, label `chore`): "`arrrrny/zorphy#1372` fixes the zorphy
emitter's langver-3.11 `List.unmodifiable([...])` collapse… The remediation:
1. After #1372 merges, run the standard zorphy release flow per PUBLISH.md
   (`./scripts/publish.sh 3.11.7`) to publish `zorphy_annotation`, `zorphy`,
   and `zorphy_migrator` `3.11.7` in lockstep to pub.dev (updated CHANGELOGs,
   README snippets, API goldens `zorphy_annotation/api.txt` + `zorphy/api.txt`).
   2. Verify the clean-checkout release gate passes on the exact release commit
   before pushing/publishing. 3. Push tag `v3.11.7` and create the GitHub
   release."

Operator comment (arrrrny, 2026-12-27): the #1372 code change landed on
master via PR #1381 (7fdd611b, merged 11:35:42Z) including #1376's emitter
change; #1376 was closed redundant; the `Depends on: #1372` edge was removed
and this task requeued to run the 3.11.7 release. Remaining #1372 acceptance
is covered by this release and `arrrrny/zuraffa_ui#345/#354/#370`.

## Summary

Ship zorphy 3.11.7 to pub.dev in lockstep across all three packages. The
behavior change (the #1372 `List.unmodifiable` emission fix) already lives on
master via #1381; this chore is the version bump + release that publishes it.
No new source behavior in this chore beyond the version/constraint/notes bump.

## Constitution Check

Repo `AGENTS.md`: 3-package version lockstep (rule 3) — publish.sh bumps all
three together; release gate hard rule — publish.sh runs the pre-publish
clean-checkout gate before any publish and the post-publish lock/api verification
before tagging; no generated files hand-edited — goldens regenerate via
`api_summary`; test pairing — no new `lib/` sources in this chore (no owed
pair). No constitution.md exists in the clone (noted, not a blocker).

## Affected Paths

- `zorphy/pubspec.yaml`, `zorphy_annotation/pubspec.yaml`,
  `zorphy_migrator/pubspec.yaml` — versions to 3.11.7 + internal
  `zorphy_annotation` constraint floor raised to `^3.11.7` (#1226)
- `zorphy/CHANGELOG.md`, `zorphy_annotation/CHANGELOG.md`,
  `zorphy_migrator/CHANGELOG.md`, root `CHANGELOG.md` — 3.11.7 entries
- `README.md`, `zorphy/README.md`, `zorphy_annotation/README.md`,
  `zorphy_migrator/README.md`, `website/src/content/docs/guides/intro.md` —
  install snippets → `^3.11.7`
- `zorphy/test/release/dependency_constraints_unchanged_test.dart` — snapshot
  advance (via publish.sh step 4b)
- `zorphy/api.txt` — regenerated post-publish with the `^3.11.7` floor (#807)
  via post_publish_verify; `zorphy_annotation/api.txt` needs no change (no
  version/constraint embedded)
- `pubspec.lock` ×4 — refreshed post-publish under `--enforce-lockfile`

## Proposed Approach

**Preferred**: run the repo's standard release flow per PUBLISH.md —
`./scripts/publish.sh 3.11.7` — from branch `feat/issue-1374`. It bumps all
three versions, raises the internal constraint floor, refreshes README snippets
and changelogs, runs the pre-publish clean-checkout gate (constraint admission,
version sync, resolve-allowed `pub get`, format, release guard tests, downstream
compat vs the latest published `zuraffa_core`, lib/src tree-diff, stacked-PR
orphan sweep), opens the release PR, publishes all three packages to pub.dev,
then post-publish verify (regenerate locks + `zorphy/api.txt` under
`--enforce-lockfile`, release guard tests, commit + push the base-green refresh),
tags `v3.11.7` + `annotation-v3.11.7`/`migrator-v3.11.7`, pushes, and creates
the GitHub release with the changelog section as body.

**Alternatives**: direct-to-master release (the 3.11.5/3.11.6 precedent) —
rejected: this brief requires a PR ending with `Closes #1374` and the pool's
review→fixes→merge chain.

Releasing from a branch publishes before the PR merges — repo-documented flow
(PUBLISH.md: "publishes to pub.dev directly"); the release commit is
version/changelog/constraint-only with no behavior change (the #1372 fix is
already merged via #1381), so shipping early is safe.

## Verification to run

- pre-publish gate green — publish.sh aborts before any publish otherwise
- pub.dev API: `zorphy`, `zorphy_annotation`, `zorphy_migrator` all at 3.11.7
- git tag `v3.11.7` on origin + GitHub release `v3.11.7` exist
- criterion 4: regenerate `arrrrny/zuraffa_ui/packages/zuraffa_ast/lib/src/ast/ui_node.zorphy.dart`
  under zorphy 3.11.7 and `dart format --output=none --set-exit-if-changed` passes

## Risks & Considerations

- pub.dev indexing lag — `publish_after_indexing` retries; `post_publish_verify`
  retries resolution up to 10×15s for indexing.
- Downstream compat aborts if the candidate annotation breaks the latest published
  `zuraffa_core` (escape hatch `ZORPHY_ALLOW_DOWNSTREAM_BREAK=1` + reason — not
  expected; no public API change, only an emission fix already on master).
- A failing pre-publish gate aborts before any publish — nothing ships half-way.

## Open Questions

- none
