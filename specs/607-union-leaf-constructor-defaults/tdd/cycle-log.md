# TDD Cycle Log — 607: union factory over a defaulted leaf

Scope: `zorphy/lib/src/emission/polymorphic_class_emitter.dart`,
`zorphy/test/emission/issue_607_union_leaf_constructor_defaults_test.dart`.

A `@ZorphyValue` leaf whose user constructor carries field-formal defaults
(`const $B({this.p = 'bp'})`) could not be exposed through a `@ZorphyUnion`
factory whose declaration omits those defaults. The `redirectCompatible` check
compared parameter NAMES only, so a declared optional parameter (`String p`)
that maps to a `required` target parameter passed the names-only check and
emitted a `const` redirect → `redirect_to_invalid_function_type`. The fix
routes that declaration to the body-factory path #291 already designed for
"the target requires what the declaration omits": every declared parameter is
forwarded by name and each omitted defaulted field is supplied from
`ZorphyFieldIr.constructorDefault` at the call site. `fromTrusted` itself is
unchanged.

## Cycle 1 — RED: a factory omitting a defaulted leaf param is a const redirect

The new behavioral test
`test/emission/issue_607_union_leaf_constructor_defaults_test.dart` encodes the
contract (a factory omitting a defaulted leaf param is a body factory, not a
const redirect; a required field is forwarded while a defaulted one falls back
to the leaf value; generated code compiles and a caller can rely on the leaf
default at the call site). Run against the base (unfixed)
`polymorphic_class_emitter.dart`, the emitter still produces a `const` redirect
and the assertions fail.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/emission/issue_607_union_leaf_constructor_defaults_test.dart
```

  → `00:54 +2 -4: Some tests failed.` against the base (unfixed) emitter — the
redirect is still emitted and the generated code does not compile:

```text
00:54 +2 -4: #607 union factory over a defaulted leaf — generated code compiles a caller can rely on the leaf default at the call site [E]
  Expected: <0>
    Actual: <3>
  Analyzing lib...

    error - emitted.dart:6:54 - The redirected constructor 'B Function({required String p, required String q})' has incompatible parameters with 'Descriptor Function({String p, String q})'. Try redirecting to a different constructor. - redirect_to_invalid_function_type

  1 issue found.

00:54 +2 -4: Some tests failed.

Failing tests:
  test/emission/issue_607_union_leaf_constructor_defaults_test.dart: #607 union factory over a defaulted leaf — emitted source a factory omitting a defaulted leaf param is a body factory, not a const redirect
  test/emission/issue_607_union_leaf_constructor_defaults_test.dart: #607 union factory over a defaulted leaf — emitted source a required field is forwarded while a defaulted one falls back to the leaf value
  test/emission/issue_607_union_leaf_constructor_defaults_test.dart: #607 union factory over a defaulted leaf — generated code compiles Descriptor.b and Wal.c analyze clean
  test/emission/issue_607_union_leaf_constructor_defaults_test.dart: #607 union factory over a defaulted leaf — generated code compiles a caller can rely on the leaf default at the call site
```

## GREEN: the factory is a body factory, the leaf default is supplied at the call site

After the `PolymorphicClassEmitter` change (infer defaults from the leaf's
`constructorDefault`, route incompatible declarations to the body-factory
path), the same test passes:

```text
00:00 +0: loading test/emission/issue_607_union_leaf_constructor_defaults_test.dart
00:00 +0: #607 union factory over a defaulted leaf — emitted source a factory omitting a defaulted leaf param is a body factory, not a const redirect
00:19 +1: #607 union factory over a defaulted leaf — emitted source fromTrusted keeps its all-supplied contract (defaults NOT moved)
00:25 +2: #607 union factory over a defaulted leaf — emitted source a required field is forwarded while a defaulted one falls back to the leaf value
00:30 +3: #607 union factory over a defaulted leaf — emitted source a factory that omits the defaulted field supplies the leaf default
00:35 +4: #607 union factory over a defaulted leaf — generated code compiles Descriptor.b and Wal.c analyze clean
00:49 +5: #607 union factory over a defaulted leaf — generated code compiles a caller can rely on the leaf default at the call site
01:25 +6: All tests passed!
```
