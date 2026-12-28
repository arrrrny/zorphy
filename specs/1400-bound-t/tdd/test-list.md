feature: 1400-bound-t
branch: fix/issue-1400
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 1400
updated_at: 1400
suite_baseline: green
---
# Test List — 1400: pre-existing boundT unused warning in regenerated example output

Backfilled from `tdd/cycle-log.md` (issue #1400; externalized remediation for the
blocked merge task on PR #1391). Root cause fixed at the source: the intent
emitter declared a `boundT` boundary helper on the `descriptorFor` dispatch path
and never referenced it. The fix lives in
`zorphy/lib/src/emission/intent_emitter/decode.dart` and was merged via #1398.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | descriptorFor dispatch path emits no dead `boundT` helper; analyzes clean under `--fatal-infos` with the exclusion removed | SC-001 | emission | DONE | `zorphy/test/emission/intent_emitter/decode_test.dart` |
| A2 | decoder still round-trips after the inline-bind change | SC-002 | emission | DONE | `zorphy/test/emission/intent_emitter/decode_test.dart` |