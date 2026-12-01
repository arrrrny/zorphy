# TDD Cycle Log — 534 (PR #540): escape `$`-bearing field names in every emitted literal

Scope: every emitter path that splices a field name into generated source —
`entity_fields_generator.dart` (`name`/`jsonKey`/`pointer`), `lens_emitter.dart`
(`path`), `json_pointer_emitter.dart` (switch arms, `startsWith`, nested paths),
`entity_descriptor_generator.dart` (`Field<T, Object?>('<field>', …)`),
`polymorphic_patch_emitter.dart` (`wire['<field>']`, `ops.containsKey`, decode
paths), `boundary_codec_emitter.dart` (`_literal` `$` arm),
`mock_fixture_emitter.dart` (`..remove('<field>')`, `..['<field>'] = …`), and
`polymorphic_class_emitter.dart` (`toString` label + braced `${<field>}` value
slot). The escape itself lives in one place — `dartStringLiteral` /
`dartStringContents` in `emission_name_helpers.dart`.

`$` is legal in a Dart identifier, so `$price` / `$$all` reach the emitters as
ordinary field names — and splicing one into a `'…'` literal opens an
interpolation the generated class cannot compile (`name: '$$all'` →
`Undefined name 'all'`). Dart has no `$$` escape for `$`, so the emitted form
must be `'\$\$all'`. Finding 1 of the #484 follow-up pointed at
`entity_fields_generator.dart`, but the identical raw splice lived on every other
path; per the behavior-contract rule they are fixed together so they cannot
drift again.

## Cycle 1 — RED: new cross-emitter test against the unfixed emitters

The new `test/emission/dollar_field_name_escape_test.dart` composes a real
`$Packed` / `$Money` library through `ArchetypeComposer` and asserts the escaped
form on every path above, the absence of every uncompilable shape, and a clean
`dart analyze --fatal-infos` on the composed source. Run against the base
(unfixed) emitters (the `zorphy/lib` tree reverted to `origin/master`), all
three behavior tests fail and the composed library does not compile.

**RED evidence (command run, output excerpted):**

```bash
dart test test/emission/dollar_field_name_escape_test.dart
```

  → `00:09 +0 -3: Some tests failed.` against the base (unfixed) emitters; the
  composed library reports `94 issues found.`, excerpt:

```text
    error - emitted.dart:418:86 - Undefined name 'price'. Try correcting the name to one that is defined, or defining the name. - undefined_identifier
    error - emitted.dart:420:83 - Undefined name 'cost'. Try correcting the name to one that is defined, or defining the name. - undefined_identifier
  warning - emitted.dart:62:120 - Unnecessary cast. Try removing the cast. - unnecessary_cast

  94 issues found.

Failing tests:
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere no raw splice of a $-bearing field name survives
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere the composed library compiles clean under --fatal-infos
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere the emitted literals carry the escaped form
```

## Cycle 2 — GREEN: one escape helper, every path routed through it

`dartStringLiteral` / `dartStringContents` in `emission_name_helpers.dart` own
the `$` escape, and every emitter path routes its spliced field name through
them. The patch emitter's `$prefix` is a generated local, not a literal segment,
so that interpolation stays real; only the name beside it is escaped. With the
fix restored the composed library analyzes clean and all three behavior tests
pass.

**GREEN evidence (command run, output excerpted):**

```bash
dart test test/emission/dollar_field_name_escape_test.dart
```

```text
00:04 +1: zorphy#534 — a $-bearing field name is escaped everywhere the emitted literals carry the escaped form
00:04 +2: zorphy#534 — a $-bearing field name is escaped everywhere no raw splice of a $-bearing field name survives
00:04 +3: zorphy#534 — a $-bearing field name is escaped everywhere the composed library compiles clean under --fatal-infos
00:08 +3: All tests passed!
```