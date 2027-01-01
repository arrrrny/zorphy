# TDD Test List — 1746: eliminate the `zorphy_annotation.Field` collision with `code_builder.Field`

Feature: promote the existing `ZorphyDescriptorField<TEntity, TValue>` typedef to
the class in `zorphy_annotation/lib/src/query/field.dart` and remove the bare
`Field` symbol, so the barrel no longer exports a name that collides with
`code_builder.Field` (issues #1667, #1746). Package version stays `4.0.0`; the
next breaking publish carries this commit. RED evidence for each cycle lives in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | Importing `zorphy_annotation` alongside another `Field` class compiles cleanly (barrel no longer exports bare `Field`) | `zorphy_annotation/test/query/field_test.dart` — group `barrel does not export bare Field (#1746)`, test `importing zorphy_annotation alongside another Field class compiles cleanly` | COMPLETE |
| 2 | `ZorphyDescriptorField` coexists unqualified with `code_builder.Field` in the `zorphy` runtime tests | `zorphy/test/runtime/query_field_survivors_test.dart` — test `coexists unqualified with code_builder.Field (#1746)` | COMPLETE |
| 3 | The promoted type keeps the descriptor behavior (name/accessors/read/write) after the rename | `zorphy_annotation/test/query/field_test.dart` — group `ZorphyDescriptorField` (stores the name and exposes the read/write accessors, …) | COMPLETE |

## Not in this PR (named, not silently dropped)

- A full mutation sweep of `lib/src/query/field.dart` — the merge gate grades it;
  this PR only renames the symbol and its references.
- The follow-up that lets `zuraffa_core` drop its `hide Field` clause and lets
  `zuraffa_codegen` use unqualified `code_builder.Field` (tracked in the PR
  follow-ups; needs the next breaking release).
