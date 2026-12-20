# Chore Issue: Acceptance follow-up for PR #1216

- **Slug**: release-3-10-0
- **Fetched**: 2026-12-20T15:10:49Z
- **Issue**: 1217
- **URL**: https://github.com/arrrrny/zorphy/issues/1217
- **State**: open
- **Author**: arrrrny
- **Labels**: chore, release, audit-closure, downstream-gate
- **Pool task**: 6c519aca-69fd-458f-aefd-072d43494903, claimed by MacbookBro-i9

## Body

Follow-up from https://github.com/arrrrny/zorphy/pull/1216 (merge task 83ac88e0-ce5d-4ac9-b6e1-b3ad2a79758e).

This PR does not cover these acceptance items from https://github.com/arrrrny/zorphy/issues/1213:

- [ ] `zorphy`, `zorphy_annotation`, and `zorphy_migrator` are prepared together at 3.10.0, preserving the repository's version-lock and two-phase release rules.
  - Why not covered: PR #1216 intentionally does not bump versions; the body states the synchronized 3.10.0 release runs afterwards via `scripts/publish.sh` on clean `master`.
- [ ] After pool review and merge, publish all three 3.10.0 packages manually on MacbookBro-i9 and verify the registry versions and tags.
  - Why not covered: post-merge release step, by the issue's own wording ("After pool review and merge").
- [ ] Annotation API golden regeneration required by the release gates is still pending.
  - Why not covered: the golden fails identically on clean master and this branch after merged #1211; tracked separately in #1214.

Release follow-through (from the PR body):
1. On clean merged `master`, run `scripts/publish.sh 3.10.0 <description>` on MacbookBro-i9.
2. Resolve any baseline-red release gate explicitly; do not skip it silently.
3. Verify `zorphy_annotation`, `zorphy`, and `zorphy_migrator` 3.10.0 on pub.dev and the `v3.10.0`, `annotation-v3.10.0`, `migrator-v3.10.0` tags.

## Comments

**coderabbitai** (2026-12-20T10:53:30Z): Automated duplicate/related-issue planner output; no additional implementation requirement.

## Verification update

The annotation API golden item is already resolved by merged base-green PR #1221 at `86918adc` (repair commit `66f25b23`). On a fresh clone of that master:

- `cd zorphy_annotation && dart test -j 2 test/api_summary_golden_test.dart` → 2 tests passed.
- `cd zorphy && dart test -j 1 test/release/tdd_backfill_completeness_test.dart test/api/api_summary_golden_test.dart` → 7 tests passed.

Issues #1214 and #1215 were closed with this evidence and their redundant pool tasks cancelled.
