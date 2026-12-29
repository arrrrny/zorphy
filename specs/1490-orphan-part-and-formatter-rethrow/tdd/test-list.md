---
feature: 1490-orphan-part-and-formatter-rethrow
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1490: refuse orphan part + rethrow formatter errors

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a library whose emitted part lacks the `part` directive is refused with a `--> fix:` message and writes no output | #1490 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_test.dart` |
| R2 | an unparseable emitted Dart fragment throws `InvalidGenerationSourceError` naming the dart_style cause instead of returning raw source | #1490 | unit | DONE | `zorphy/test/shared_part_builder_emission_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the `_format` seam formats valid emitted Dart through the consumer's formatter policy | #1490 | unit | DONE | `zorphy/test/shared_part_builder_emission_test.dart` |
| N2 | the per-session package-graph regression (#1438) stays green | #1490 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_test.dart` |
