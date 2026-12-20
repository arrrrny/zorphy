## Summary

Prepare the synchronized **3.10.0** release of `zorphy`, `zorphy_annotation`, and `zorphy_migrator` from current master `86918adc`.

- All three package versions and `zorphy`’s runtime version are 3.10.0.
- The four changelogs cover the actual `v3.9.6..master` range, including the mutation-engine migration and subsequent base-green fixes.
- README/install snippets and the `zorphy` API golden are synchronized.
- Relevant lockfiles carry the local 3.10.0 package versions.
- Internal `zorphy_annotation` constraints were `^3.9.6` at merge time; the #1226 follow-up raised them to `^3.10.0` (the codec APIs need it) and moved the raise into the release commit.

Refs #1217

## Verification

- `scripts/check_version_sync.sh` — passed; all three packages at 3.10.0 with matching internal constraints.
- `bash scripts/check_internal_constraints.sh` — passed; constraints name the 3.10.0 release after the #1226 follow-up raised them from `^3.9.6`.
- `scripts/publish.sh 3.10.0 "Synchronized 3.10.0 release with the migrated mutation engine and accumulated master fixes" --dry-run` — passed and printed the expected three-package publish/tag plan; no files changed. Log `/tmp/zorphy-310-publish-plan-final.log`.
- Main `zorphy` suite — **3,607 passed, 1 skipped, 2 failed** under shared-host load. Both failures passed in isolation: CLI/MCP E2E 3/3 in 1m39s (`/tmp/zorphy-310-e2e-rerun.log`) and all four cost guards (`/tmp/zorphy-310-cost-guard-rerun.log`). A clean full-suite rerun has not completed; hosted CI remains authoritative.
- `zorphy_annotation` suite — **324/324 passed** (`/tmp/zorphy-310-annotation-test.log`).
- `zorphy_migrator` suite — **193/193 passed** (`/tmp/zorphy-310-migrator-test.log`).
- Targeted release guard `dart test -j 2 test/release/ test/mutation_scope_inventory_test.dart` — **346 passed, 1 skipped** (`/tmp/zorphy-310-release-guard-resume.log`).
- Example build — passed, five outputs in 54s (`/tmp/zorphy-310-example-build.log`).
- Analyze — no issues in `zorphy`, `zorphy_migrator`, and example (`/tmp/zorphy-310-analyze.log`, `/tmp/zorphy-310-migrator-analyze.log`, `/tmp/zorphy-310-example-analyze.log`).

## Verification limits

- No full local mutation sweep was run. Full local mutation remains explicit opt-in; hosted certification is authoritative.
- The main suite’s two load-sensitive failures are disclosed above rather than represented as a clean full-suite pass.
- Publication is deliberately **not** performed by this PR. After pool merge, publish from a fresh clean merged-master checkout on this machine with `scripts/publish.sh 3.10.0 <description>`, then verify all three registry versions and the `v3.10.0`, `annotation-v3.10.0`, and `migrator-v3.10.0` remote tags.

## Process lines

- `skill sync: n/a` — release metadata only; no exported agent-skill behavior changes.
- `test-after waiver: release-only version/changelog/README/API/lock metadata; no runtime behavior changed. Existing release and version guards validate the metadata.`
