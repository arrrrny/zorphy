# TDD Test List — 607 (PR #609): a union factory over a defaulted leaf

Feature: a `@ZorphyUnion` factory declaration that omits a defaulted leaf
constructor parameter must be emitted as a BODY factory, not as a `const`
redirect. The `redirectCompatible` check compared parameter NAMES only, so a
declared optional parameter mapping to a `required` target parameter passed the
check and emitted `const factory U.b({String p}) = B.fromTrusted`, which Dart
rejects (`redirect_to_invalid_function_type`). The fix routes that declaration
to the body-factory path #291 already designed: every declared parameter is
forwarded by name and each omitted defaulted field is supplied from
`ZorphyFieldIr.constructorDefault` at the call site. `fromTrusted` itself is
unchanged. Companion to
`specs/607-union-leaf-constructor-defaults/tdd/cycle-log.md`; RED→GREEN
evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A factory omitting a defaulted leaf param is a body factory, not a `const` redirect | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 2 | `fromTrusted` keeps its all-supplied contract — defaults are NOT moved into it | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 3 | A required field is forwarded while a defaulted one falls back to the leaf value | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 4 | A factory that omits the defaulted field supplies the leaf default at the call site | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 5 | The generated `Descriptor.b` and `Wal.c` analyze clean (no `redirect_to_invalid_function_type`) | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 6 | A caller can rely on the leaf default at the call site | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 7 | A nullable optional parameter keeps the leaf default on the body path (review finding: preserve nullable defaults) | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 8 | A redirect that would carry an inferred default takes the body path (review finding: reject redirects with inferred defaults) | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |
| 9 | A forwarded default naming the leaf's static member is refused with a diagnostic (review finding: forwarded defaults must resolve in the union scope) | `zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart` | DONE |

## Notes

- Rows 1–4 and 7–9 assert the EMITTED source against the real
  `PolymorphicClassEmitter`, so the redirect/body-factory decision is pinned at
  the emission boundary rather than inferred from a resolved IR.
- Rows 5–6 generate a program and run `dart analyze` over it, so "the generated
  code compiles" is proven by the analyzer that rejected the base output — the
  same `redirect_to_invalid_function_type` error the RED cycle recorded.
- Rows 7–9 pinned the #609 review findings, which narrowed the body-path
  defaults to exactly what a body factory can carry: a nullable default, no
  inferred default in a redirect, and no forwarded default that would not
  resolve in the union's own scope.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.
