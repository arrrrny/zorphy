---
feature: 003-master-merge-ci
branch: feat/issue-392
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 0
planned_at: 5870a52
updated_at: 5870a52
suite_baseline: green
---
# Test List — 003: master merge + CI (brownfield)

Backfilled brownfield (issue #392, scope B). This feature has a `plan.md` but no
`spec.md` — it is a CI/merge-process feature with no user-visible runtime
surface, so it carries no acceptance behaviors of its own. Its invariants are
enforced by the release/CI gates, credited `BASELINE` here.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | The merge gate is `./scripts/local_ci.sh` (private repos) / `gh pr checks` (public) | plan.md | characterization | BASELINE | `scripts/local_ci.sh` + CI workflows |

## Out of scope

- Runtime behavior: none — this is a process/CI feature.

## Verification commands

- Gate: `./scripts/local_ci.sh`
- Full suite: `dart test`