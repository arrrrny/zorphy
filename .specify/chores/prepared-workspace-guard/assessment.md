# Chore Assessment: Remove git-tracked prepared-workspace.tar.gz and guard the CI archive step

- **Slug**: prepared-workspace-guard
- **Created**: 2026-12-29T12:40:00Z
- **Source**: https://github.com/arrrrny/zorphy/issues/1436 (pasted body; label `chore`)
- **Verdict**: in scope
- **Size**: small

## Report (verbatim or summarized)

Issue #1436 ([repo/ci] Remove git-tracked 81.4 MB prepared-workspace.tar.gz and guard CI archive step):
An 81,383,263-byte `prepared-workspace.tar.gz` is committed at the repository root (commit
`a21ac931`, `2026-12-24`, `forklift-merge`) and missing from `.gitignore`. On every PR,
`.github/workflows/ci.yaml:789` re-archives the working tree into
`$RUNNER_TEMP/prepared-workspace.tar.gz` without excluding `prepared-workspace.tar.gz`, so the
committed archive is recursively included inside every uploaded CI artifact (jobs `analyze`,
`test`, `build_runner_smoke`, `analyzer_compat`). Impact: bloats every fresh clone by ~81 MB and
wastes CI upload/download/extract bandwidth and storage.

## Summary

Remove the accidentally-committed 81 MB archive from tracking, stop it from being re-archived by
the CI `prepare` step, and document the optional history rewrite. This is a chore (CI hygiene /
config cleanup), not a bug and not a feature.

## Constitution Check

No `.specify/constitution.md` exists in this repo; the governing document is `AGENTS.md` (v3.0.0
constitution). The approach touches no Dart source, no codegen output, no package versions, and no
release/publish flow, so no non-negotiable rule (code_builder-only emission, version locking,
mutation scope, test pairing, stacked-PR integrity) is engaged. The only repo rule near the change
is "test files are paired 1:1 with hand-written package sources" — irrelevant, no `lib/**` is
touched. The change adds a `.gitignore` entry and a `tar --exclude` flag: additive guard rails only.

## Affected Paths

- `prepared-workspace.tar.gz` — tracked blob at repo root (81,383,263 bytes), still on `master` at
  `ed3ba965`; the accidental commit `a21ac931` staged it.
- `.github/workflows/ci.yaml:789` — the prepare step: `tar -czf "$RUNNER_TEMP/prepared-workspace.tar.gz" --exclude=.git .` (no tarball exclude). Lines 794 (upload path), 809/853/904/931 (extract jobs) are unchanged consumers, not producers.
- `.gitignore` — needs a `prepared-workspace.tar.gz` entry (none exists today; the only near-match is an unrelated comment).

## Proposed Approach

**Preferred**: three additive/removal changes on one branch off `master`:
1. `git rm prepared-workspace.tar.gz` — untracks the archive on the branch (acceptance item 1).
2. Append `prepared-workspace.tar.gz` to `.gitignore` — keeps it out of any future local prepare/run
   (acceptance item 2).
3. Change the `prepare` step in `.github/workflows/ci.yaml:789` to
   `tar -czf "$RUNNER_TEMP/prepared-workspace.tar.gz" --exclude=.git --exclude=prepared-workspace.tar.gz .`
   — the archive can no longer swallow itself or the committed copy (acceptance item 3).

Verification is a red/green proof of the tar guard, run locally with the exact command shape:
- **Red**: the current command (no exclude) in a tree containing the tarball → the archive contains
  `./prepared-workspace.tar.gz`.
- **Green**: the same command with `--exclude=prepared-workspace.tar.gz` → the archive does not.
Plus `git check-ignore -v prepared-workspace.tar.gz` after the `.gitignore` edit, and a
`git ls-tree`/`git status` proof the archive is untracked after `git rm`.

**Alternatives** (optional guard against committed `*.tar.gz` in CI): a pre-flight
`git ls-files '*.tar.gz'` fail-fast in the prepare job. The issue marks it optional; skipped to
keep the diff to what the issue names (one flag on one command). `git filter-repo` history cleanup:
documented in the PR body, NOT executed — rewriting `master` history would re-author every commit,
break stacked-PR integrity, and is a separate coordinated operation, not part of this PR.

**Paths likely to change**:
- `prepared-workspace.tar.gz` (deleted from tracking)
- `.gitignore` (one entry)
- `.github/workflows/ci.yaml` (one flag)

**Verification to run**:
- tar red/green proof (exact command shape, archive listing checked with `tar -tzf`)
- `git check-ignore -v prepared-workspace.tar.gz`
- `git status --porcelain` clean + branch pushed + PR open with `Closes #1436`
- no Dart/test slice applies (no `lib/**` or test file touched); full suite deferred to the merge gate

## Risks & Considerations

- History still contains the blob (81 MB in past commits) until a filter-repo rewrite — accepted and
  documented as optional; the working tree/clone bloat and CI bloat are fixed by this PR.
- The `--exclude` pattern must match GNU tar's member name `./prepared-workspace.tar.gz`; the red/green
  proof verifies the exact pattern on the host tar before merging.
- Extract jobs (lines 809/853/904/931) consume the artifact and are unaffected by the producer fix.

## Open Questions

- None blocking. The optional committed-`*.tar.gz` guard is deferred (issue marks it optional).
