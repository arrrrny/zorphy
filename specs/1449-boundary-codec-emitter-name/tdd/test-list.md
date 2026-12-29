---
feature: 1449-boundary-codec-emitter-name
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1449: BoundaryCodecEmitter enhanced-enum `.name` + `Set<T?>` null guard

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | boundary encoding emits the enhanced enum's constant identifier (`EnumName(...).name`) at all four sites, and the boundary+patch round-trips keep the constant | #1449 | unit | DONE | `zorphy/test/generation/enhanced_enum_name_set_test.dart`, `zorphy/test/release/wire_capability_matrix_test.dart` |
| R2 | a non-nullable `Set<T?>` boundary encode emits no element-derived null guard, so the generated program analyzes clean under `--fatal-infos` and round-trips the null element | #1449 | example | DONE | `zorphy/test/generation/enhanced_enum_name_set_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `_wireExpression`/`_encodeElement` enum sites and the nested-set enum element emit the constant name | #1449 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` |
| N2 | the type-param fallback emits `EnumName(e).name` and `Set<String?>` emits `$sorted` with no null guard | #1449 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/encode_typeparams_test.dart` |
