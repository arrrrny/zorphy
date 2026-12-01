# TDD Cycle Log — 534: escape `$` in emitted field literals

Scope: `zorphy/lib/src/emission/entity_fields_generator.dart` (the
`name` / `jsonKey` / `pointer` splices, via the new `_literal` helper).

`EntityFieldsGenerator` spliced each payload field name straight into a
single-quoted Dart string literal. A field name containing `$` is a legal Dart
identifier (`$$all`, `$price`), but raw inside a single-quoted literal it starts
an interpolation the generated class cannot compile:

```dart
name: '$$all', jsonKey: '$$all', pointer: '/$$all',   // Undefined name 'all'
```

This is the major finding from the PR #484 review (issue #534), pre-existing but
first exercised by a `$`-named fixture.

## Cycle 1 — RED: new test against the unfixed emitter

The new test `escapes $ in emitted field literals (compile-safe)` in
`test/emission/entity_fields_generator_test.dart` was run against the base
(unfixed) emitter — `_literal` not yet applied to the splices. The `$Packed`
fixture with a field literally named `$$all` fails on the escaped-literal
assertion while the raw, non-compiling literal is still emitted.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/emission/entity_fields_generator_test.dart --plain-name "escapes \$ in emitted field literals (compile-safe)"
```

  → `00:00 +0 -1: Some tests failed.` against the base (unfixed) emitter; excerpt:

```text
  Expected: contains 'name: \'\\$\\$all\''
    Actual: '... static const ZorphyField<Packed,String> $$all = ZorphyField<Packed, String>(name: \'$$all\', jsonKey: \'$$all\', pointer: \'/$$all\', get: _get$$all, set: _set$$all);\n'
     Which: does not contain 'name: \'\\$\\$all\''

  test/emission/entity_fields_generator_test.dart 314:7  main.<fn>.<fn>

00:00 +0 -1: Some tests failed.

Failing tests:
  test/emission/entity_fields_generator_test.dart: EntityFieldsGenerator escapes $ in emitted field literals (compile-safe)
```

## Cycle 2 — GREEN: route every spliced name through `_literal`

`String _literal(String value) => value.replaceAll(r'$', r'\$');` escapes the
field name for a single-quoted literal, and the `name` / `jsonKey` / `pointer`
splices now go through it. The `$$all` registry-rename candidate is a member
identifier, not a string literal, so it needs no escaping. The test now proves
the escaped form (`name: '\$\$all'`, `jsonKey`, `pointer`) is emitted and the raw
form is gone.

**GREEN evidence (command run, output excerpted):**

```bash
dart test -j 2 test/emission/entity_fields_generator_test.dart --plain-name "escapes \$ in emitted field literals (compile-safe)"
```

```text
00:00 +0: EntityFieldsGenerator escapes $ in emitted field literals (compile-safe)
00:00 +1: All tests passed!
```