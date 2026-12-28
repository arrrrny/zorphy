---
feature: 1400-bound-t
loop: outside-in
spec_criteria: 1
suite_baseline: green
---
# Test List — 1400: pre-existing boundT unused warning in regenerated example output

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | the `descriptorFor` dispatch path declares no dead `boundT` helper; the generated dispatch part analyzes clean under `--fatal-infos` with the example exclusion removed and still round-trips | #1400 | example | DONE | `zorphy/test/emission/intent_emitter/decode_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the static-fromWire branch of a descriptor-less generic leaf still emits and uses the `boundT` helper | #1400 | unit | DONE | `zorphy/test/emission/intent_emitter/decode_test.dart` |
