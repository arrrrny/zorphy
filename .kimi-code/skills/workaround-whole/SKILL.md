---
name: workaround-whole
description: Run the full workaround revert end-to-end — assess, revert (TDD-driven), verify, and open a PR — for a tracked .workarounds/<slug>/
compatibility: Requires spec-kit project structure with .specify/ directory and the workaround extension
metadata:
  author: arrrrny
  source: workaround:workaround-whole
  version: 1.0.0
---

# Workaround Whole (end-to-end revert)

Drive one tracked workaround from assessment to a PR-ready branch in a single
pass, composing the six `speckit-workaround-*` commands in order. Use this when
a `.workarounds/<slug>/workaround.md` is `READY TO REVERT` (its upstream issue
is resolved) and you want the whole flow without invoking each command by hand.

## The six component commands (call these directly to pause between steps)

- `/skill:speckit-workaround-assess <slug>` — write `.workarounds/<slug>/assessment.md`
- `/skill:speckit-workaround-revert <slug>` — remove the workaround and land the
  proper implementation (TDD red-green-refactor when `tdd_enabled` is true)
- `/skill:speckit-workaround-verify <slug>` — cold-context check: zero
  `WORKAROUND(<slug>)` markers, every exit criterion met, and `speckit.tdd.verify`
  green in TDD mode
- `/skill:speckit-workaround-pr <slug>` — open the PR linking the tracking issue

`/skill:speckit-workaround-list <slug>` lists/surfaces candidates and
`/skill:speckit-workaround-record <slug>` records a new workaround — they are
not part of the revert chain.

## End-to-end order

1. **Assess** — `/skill:speckit-workaround-assess <slug>`. Confirm the verdict is
   `ready` (upstream issue closed, workaround sites still present). If `blocked`,
   stop and report why; do not proceed.
2. **Revert** — `/skill:speckit-workaround-revert <slug> --branch`. The `--branch`
   flag creates the isolated `<branch_prefix>/<slug>` branch (default
   `workaround/<slug>`, named from `branch_prefix` in `workaround-config.yml`)
   before any change, so the revert and the PR land on that branch (the config
   has no key that requests a branch on its own — `--branch` is what creates it).
   In TDD mode this drives the red-green-refactor loop and logs
   `.workarounds/<slug>/tdd/cycle-log.md`.
3. **Verify** — `/skill:speckit-workaround-verify <slug>`. Must show zero
   `WORKAROUND(<slug>)` markers and every exit criterion met; in TDD mode
   `speckit.tdd.verify` must pass. A red verify is a stop, not a retry loop.
4. **PR** — `/skill:speckit-workaround-pr <slug>`. Open the PR linking the same
   tracking issue (or the cross-repo issue), with the assessment and verification
   evidence in the body.

## Guardrails

- Never skip **verify** before **pr**: an unreverted marker or a failing TDD
  verification means the workaround is not fully removed.
- If any step returns `blocked` or red, stop and report — do not force the
  remaining steps to manufacture a green.
- One slug per pass; do not chain multiple slugs into a single PR.