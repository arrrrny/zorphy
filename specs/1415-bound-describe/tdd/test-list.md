---
feature: 1415-bound-describe
loop: outside-in
spec_criteria: 1
suite_baseline: green
---
# Test List — 1415: dead `_boundaryDescribe` helper in regenerated leafless parts

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a leafless abstract root/intermediate part emits no dead `_boundaryDescribe` helper, and the regenerated example analyzes clean under `--fatal-infos` | #1415 | example | DONE | `zorphy/test/golden/boundary_codec_golden_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | a part with a local concrete leaf keeps the `_boundaryDescribe` helper it references | #1415 | unit | DONE | `zorphy/test/golden/boundary_codec_golden_test.dart` |
