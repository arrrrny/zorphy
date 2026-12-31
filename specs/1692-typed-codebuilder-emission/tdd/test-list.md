---
feature: 1692-typed-codebuilder-emission
branch: feat/issue-1700
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: 304b2a4e
updated_at: 304b2a4e
suite_baseline: green
---
# Test List — 1692: convert raw `Code(...)` residuals to typed `code_builder` AST

Backfilled for issue #1692 (scope B). The increment converts the convertible
raw `Code(` residuals in the named emission files to typed `code_builder`
nodes and keeps emitted output byte-identical (the boundary/descriptor goldens
are the oracle); irreducible sites stay and are named per file in
`raw_code_conversion_guard_test.dart`. States: `DONE` (credited with a real
asserting test), `TODO` (no test → a behavior for the next cycle).

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | Every convertible raw `Code(` residual in the named emission files is a typed node | FR-1 | example | DONE | `test/emission/raw_code_conversion_guard_test.dart` |
| A2 | Emitted output is byte-identical to the pre-conversion goldens | FR-2 | example | DONE | `test/emission/boundary_codec_emitter/towire_body_test.dart`, `fromwire_body_test.dart` |
| A3 | Irreducible sites are named in the conversion guard, not silently kept | FR-3 | example | DONE | `test/emission/raw_code_conversion_guard_test.dart` |

## Inner loop: unit behaviors

### `zorphy/lib/src/emission/boundary_codec_emitter/`

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U1 | `towire_body.dart` schemaVersion write and remaining convertible sites are typed | FR-1 | example | DONE | `test/emission/boundary_codec_emitter/towire_body_test.dart` |
| U2 | `fromwire_body.dart` else-arm / ignored-field path is typed | FR-1 | example | DONE | `test/emission/boundary_codec_emitter/fromwire_body_test.dart` |

### `zorphy/lib/src/contract_test/contract_test_ast_emitter/`

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U3 | contract emitter residuals converted, output unchanged | FR-1 | example | DONE | `test/contract_test/contract_test_ast_emitter/ast_helpers_test.dart`, `descriptor_rows_test.dart` |