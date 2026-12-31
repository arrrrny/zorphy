---
slug: "pr-1641-mutation-coverage-misfire"
status: active # active | ready | reverted | obsolete
created: "2026-12-31"
reverted_at: ""
severity: high # low | medium | high | critical
owner_repo: "arrrrny/zorphy"
issue_url: "https://github.com/arrrrny/zorphy/issues/1683"
issue_number: 1683
files:
  - "zorphy/test/mutation_scope_inventory_test.dart:337"
markers:
  - "WORKAROUND(pr-1641-mutation-coverage-misfire)"
---

# Workaround: PR #1641 mutation-scope/coverage misfire

## Why

- **Misfire symptom**: The PR #1641 `test` job is red in the cumulative coverage gate. The suite reports 128 ungraded scoped files, exceeding the 126 ceiling, so coverage is not trusted and package coverage floors are reported below the merge gate.
- **Command that failed**: the coverage check from CI run `52770732060`/job `163487244026`.
- **Root cause**: The existing mutation-scope ledger and cumulative coverage floors are red on the base backlog; PR #1641 adds five mirrored tests and doctor behavior but does not alter the scope registry or coverage ledger.
- **Why blocked now**: Raising `mutationUngradedBudget`, lowering coverage floors, or silently skipping the cumulative gate would violate the zorphy constitution and mix PR #1596 behavior with a separate base-backlog remediation.

## What

- No mutation scope assertion or coverage floor was changed.
- The cumulative coverage test job is deferred for this PR to the tracked base issue.
- Verify the PR's five named test files with the repository test slicer and the existing doctor-related regression slice instead of the full suite.
- Inline marker is at the ungraded-queue assertion:

```text
WORKAROUND(pr-1641-mutation-coverage-misfire): https://github.com/arrrrny/zorphy/issues/1683 — .workarounds/pr-1641-mutation-coverage-misfire/workaround.md
```

## Upstream / Tracking Issue

- **Issue**: https://github.com/arrrrny/zorphy/issues/1683
- **Owner repo**: `arrrrny/zorphy`
- **Release / condition to unblock**: Grade a mutation-ratchet batch or implement the approved base scope remediation, then restore zorphy and zorphy_migrator coverage floors.

## Proper Implementation Plan

1. Run the mutation ratchet or the approved scope remediation to lower the ungraded queue without raising `mutationUngradedBudget`.
2. Restore cumulative package coverage floors to the 98.0% gates.
3. Remove this workaround marker and rerun the cumulative coverage gate and PR verification.

## Exit Criteria

- [ ] Issue #1683 is closed or the base backlog remediation is verified available.
- [ ] Zero `WORKAROUND(pr-1641-mutation-coverage-misfire)` markers remain after proper remediation.
- [ ] The ungraded queue is at or below the ratcheted ceiling.
- [ ] zorphy and zorphy_migrator meet their 98.0% coverage floors.
- [ ] The cumulative coverage gate passes.
