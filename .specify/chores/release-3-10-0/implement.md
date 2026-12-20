# Chore Implementation: synchronized zorphy 3.10.0

- **Slug**: release-3-10-0
- **Status**: applied
- **Branch**: `chore/release-3.10.0`
- **Base**: `86918adc` (current `origin/master` when committed)
- **Release commit**: `a254f838`

## Changes

Prepared all three packages at 3.10.0, synchronized `zorphy/lib/src/version.dart`, README/install snippets, `zorphy/api.txt`, relevant lockfiles, and four changelogs covering the actual `v3.9.6..master` range. Internal `zorphy_annotation` constraints remain `^3.9.6` for the publish script's post-publish phase.

## Verification

- Version sync and internal-constraint admission guards pass.
- Publish dry-run passes and prints the expected three-package plan (`/tmp/zorphy-310-publish-plan-final.log`).
- Main suite: 3,607 passed, 1 skipped, 2 load-sensitive failures; both passed in isolation. Logs `/tmp/zorphy-310-full-test.log`, `/tmp/zorphy-310-e2e-rerun.log`, `/tmp/zorphy-310-cost-guard-rerun.log`.
- Annotation suite: 324/324 (`/tmp/zorphy-310-annotation-test.log`).
- Migrator suite: 193/193 (`/tmp/zorphy-310-migrator-test.log`).
- Targeted release guards: 346 passed, 1 skipped (`/tmp/zorphy-310-release-guard-resume.log`).
- Example build passed; analyze is clean in zorphy, migrator, and example.

## Deviations from Assessment

- The ignored chore evidence is committed separately from the 16-file release commit so the package release commit remains limited to intended release artifacts.
- The full main suite is not represented as clean: its two load-sensitive failures and successful isolated reruns are disclosed in the PR body. Hosted CI owns final certification.
- No full local mutation sweep was run.
- Publication remains post-pool-merge on this machine.
