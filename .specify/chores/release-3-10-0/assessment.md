# Chore Assessment: Publish synchronized zorphy 3.10.0

- **Slug**: release-3-10-0
- **Created**: 2026-12-20T15:10:49Z
- **Source**: https://github.com/arrrrny/zorphy/issues/1217
- **Verdict**: in scope
- **Size**: medium

## Report

Prepare `zorphy`, `zorphy_annotation`, and `zorphy_migrator` together at 3.10.0 after the merged mutation-engine migration. Preserve version lock and the two-phase clean-checkout release rules. After pool review and merge, manually publish all three on MacbookBro-i9 and verify registry versions and all three tags.

## Summary

This is a synchronized release-preparation and publication chore. The implementation migration is already merged in PR #1216; this branch prepares its versioned release artifacts without publishing before review.

## Constitution Check

`AGENTS.md` requires all three packages at the same version, API goldens current, deterministic release gates, and a pristine-clone pre-publish gate followed by post-publish lock verification. `PUBLISH.md` requires real changelog entries, synchronized README install snippets, `sip_cli`, and `scripts/publish.sh` for publication. The release branch will preserve the previous internal annotation constraint until the script's post-publish phase, as required by issue #325.

## Affected Paths

- `zorphy/pubspec.yaml`, `zorphy/lib/src/version.dart`, `zorphy/CHANGELOG.md`, `zorphy/api.txt`
- `zorphy_annotation/pubspec.yaml`, `zorphy_annotation/CHANGELOG.md`, `zorphy_annotation/api.txt`
- `zorphy_migrator/pubspec.yaml`, `zorphy_migrator/CHANGELOG.md`
- Root `CHANGELOG.md` and the README/install files owned by `scripts/publish.sh`
- `.specify/chores/release-3-10-0/`

## Proposed Approach

**Preferred**: On `chore/release-3.10.0` from merged master `86918adc`, write the real 3.10.0 changelog entries and synchronize package versions, the CLI version constant, README install snippets, and API goldens. Run focused and release gates, commit and push the branch, and open a PR closing #1217 for pool review/fix/merge. Do not invoke the publishing half of `scripts/publish.sh` before that merge. After merge, use a fresh clean merged-master checkout on MacbookBro-i9 and follow `PUBLISH.md`/`scripts/publish.sh` for the manual two-phase publication, then verify pub.dev and `v3.10.0`, `annotation-v3.10.0`, `migrator-v3.10.0`.

**Verification to run**:
- Focused version, API golden, TDD completeness, and release artifact tests.
- `dart analyze --fatal-infos` and formatting in all three packages.
- Full package suites with concurrency capped at 2.
- `scripts/publish.sh 3.10.0 <description> --dry-run` to inspect the exact release plan without side effects.
- After merge only: the real clean-checkout pre-publish and post-publish gates on MacbookBro-i9.

## Risks & Considerations

- `scripts/publish.sh` creates a PR and then publishes immediately; running it on the preparation branch would bypass the required pool review.
- The internal `zorphy_annotation: ^3.9.6` constraint must remain in the release commit until the new version exists; the script owns its post-publish bump.
- Current master contains later base-green and analyzer repairs beyond PR #1216, so the release notes must describe the actual `v3.9.6..master` range.
- Full local mutation is not part of this release preparation; hosted certification remains authoritative.

## Open Questions

- None for preparation. Publication waits for the pool merge and a fresh clean checkout.
