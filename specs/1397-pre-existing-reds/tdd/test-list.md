---
feature: 1397-pre-existing-reds
branch: base/fix-test-pairing-79f2e330
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 203320de
updated_at: 203320de
suite_baseline: green
---
# Test List — 1397: pre-existing reds blocking PR #1391 merge

Backfilled (issue #392, scope B). This spec records two pre-existing reds on
the base that a concurrent lane fixed at their source (#1397/#1398, merged).
The full cycle evidence, root causes and RED/GREEN commands live in
`tdd/cycle-log.md`; this list credits the behaviors `DONE` where a real asserting
test or check passes with the fix.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | regenerating `zorphy/example` with the fixed intent emitter yields no dead `boundT` helper (`unused_element` under `--fatal-infos`) | #1397 | example | DONE | `zorphy/test/emission/intent_emitter/decode_test.dart` |
| R2 | the emitter-smoke fixture has no redundant `zorphy_annotation` import (`unnecessary_import` under `check_downstream_compat.sh` phase 2) | #1397 | example | DONE | `scripts/check_downstream_compat.sh` (phase 2) / `test/release/downstream_compat_guard_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `_dispatchDecodeBody` binds the plain decoder inline for a generic leaf, dropping the dead `boundT` helper | #1397 | example | DONE | `zorphy/test/emission/intent_emitter/decode_test.dart` |
| N2 | `scripts/emitter_smoke/shapes.dart` imports annotations only via `zuraffa_core` (no redundant direct import) | #1397 | example | DONE | `scripts/check_downstream_compat.sh` (phase 2) |

Both reds fixed and green by #1397/#1398; no TODOs. (`#1383` crosslib errors are
a separate, out-of-scope item per the cycle-log.)