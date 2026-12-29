---
feature: 1446-intent-digest-sort
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1446: ZorphyIntentDigest UTF-8 key sort + JS/VM double parity + maxDepth

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | map keys in the intent canonical JSON sort by UTF-8 bytes, not UTF-16 code units (VM and JS targets agree) | #1446 | unit | DONE | `zorphy_annotation/test/intent_test.dart`, `zorphy/test/generation/polymorphic_intent_digest_test.dart` |
| R2 | `ZorphyIntentDigest.compute`/`canonicalJson` expose an optional `maxDepth` parameter (default `zorphyWireMaxDepth`) | #1446 | unit | DONE | `zorphy_annotation/test/intent_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | keys mixing supplementary-plane `U+1F600` with BMP `U+E000` order U+E000 first | #1446 | unit | DONE | `zorphy_annotation/test/intent_test.dart` |
| N2 | exceeding the optional `maxDepth` reports the depth violation instead of silently truncating | #1446 | unit | DONE | `zorphy_annotation/test/intent_test.dart` |
