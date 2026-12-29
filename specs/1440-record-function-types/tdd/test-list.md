---
feature: 1440-record-function-types
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1440: referType / replaceDollarTypesWithConcrete corrupt Record and Function types

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `referType` rewrites `$`-prefixed types inside Record and Function types without truncating at the first `<` or last `>` | #1440 | unit | DONE | `zorphy/test/ast/type_ref_test.dart` |
| R2 | `replaceDollarTypesWithConcrete` rewrites `$` types inside Record and Function types while preserving generics and nullable structure | #1440 | unit | DONE | `zorphy/test/helpers/type_text_test.dart` |
| R3 | `declaredTypeText` recurses into Record and Function fields so an import-prefixed field keeps its prefix | #1440 | unit | DONE | `zorphy/test/parser/declared_type_text_test.dart` |
| R4 | the boundary codec refuses a Record/Function field with a clear `StateError` instead of emitting a crashing scalar `jsonEncode` codec | #1440 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/classify_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `referType` keeps positional records, named records, and generic function types intact | #1440 | unit | DONE | `zorphy/test/ast/type_ref_test.dart` |
| N2 | `replaceDollarTypesWithConcrete` keeps nullable and nested-generic Record/Function types intact | #1440 | unit | DONE | `zorphy/test/helpers/type_text_test.dart` |
| N3 | a Function type whose return type is parenthesized (a Record or a parenthesized generic) is refused too | #1440 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/classify_test.dart` |
