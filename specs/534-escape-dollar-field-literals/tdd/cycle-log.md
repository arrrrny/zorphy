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

## Cycle 3 — RED: the rebuild-switch fallback must be conditional (CodeRabbit follow-up)

The CodeRabbit review on #540 flagged that `_rebuild` in
`entity_descriptor_generator.dart` / `json_pointer_emitter.dart` drops the
generic (type-parameterized) leaves `_concreteLeavesBelow` skips, so a
non-generic root that also admits a `Box<T>` leaf yields a non-exhaustive
switch. The first attempt restored an UNCONDITIONAL `_ => entity` / `_ => root`
arm — which is itself wrong: on an already-exhaustive switch that arm is an
`unreachable_switch_case`, and the emitted library fails `dart analyze
--fatal-infos`. The existing typed-copyWith suite pins exactly that, so it goes
RED before the conditional design lands.

**RED evidence (command run, output excerpted):**

```bash
dart test test/emission/issue_432_copywith_typed_params_test.dart
```

  → `00:22 +9 -1: Some tests failed.` with the unconditional fallback arm; the
  composed library reports `5 issues found.`, excerpt:

```text
    warning - emitted.dart:77:13 - This case is covered by the previous cases. Try removing the case clause, or restructuring the preceding patterns. - unreachable_switch_case
    warning - emitted.dart:847:11 - This case is covered by the previous cases. Try removing the case clause, or restructuring the preceding patterns. - unreachable_switch_case

  5 issues found.

Failing tests:
  test/emission/issue_432_copywith_typed_params_test.dart: issue #435 — sentinel declaration follows effective leaf fields an overridden nullable field does not force the sentinel declaration
```

## Cycle 4 — GREEN: conditional fallback + escaped shared-key allowlist

`_omitsGenericLeaf` gates the fallback arm so it is emitted ONLY when a generic
subtree was actually skipped (a genuinely non-exhaustive switch), and the patch
emitter's shared-field allowlist routes through `dartStringLiteral` so a
`$`-bearing name is a literal string, not an interpolation. The analyzer
acceptance in `dollar_field_name_escape_test.dart` now also rejects a nonzero
`dart analyze` exit that produced no diagnostic (a crashed analysis) while still
accepting warning-only results.

**GREEN evidence (command run, output excerpted):**

```bash
dart test test/emission/
```

```text
01:18 +100: All tests passed!
```
## Cycle 5 — fec4066b: sections_a.dart encodeKey/keyDigest `$-escape` templates (zorphy#534)

The fec4066b increment rebuilt the `encodeKey` map and the `keyDigest` map in
`zorphy/lib/src/emission/entity_descriptor_generator/sections_a.dart` with
`dartStringLiteral` inside `Code(...)` templates so a `$`-bearing key emits as
`'\$price'` — the old `literalMap`/`literalString` build spliced the key raw and
emitted an uncompilable `'$price'` (`Undefined name 'price'`). This raised the
file's raw `Code(` count 5→7; the two new sites are the same deferred idiom as
the accepted-irreducible `keyDigestOf`/`keyComponent` (code_builder 4.13.0
`literalString` does not escape `$` and exposes no typed escaper), so
`raw_code_conversion_guard_test.dart`'s sections_a target moved 5→7 to record
them honestly rather than silently.

**RED evidence (command run, output excerpted):**

```bash
dart test test/emission/dollar_field_name_escape_test.dart
```

run against the pre-fec4066b sections_a.dart (the literalMap build restored):

  → `00:15 +0 -3: Some tests failed.` — the emitted `'$price'` is uncompilable
  (undefined identifier); excerpt:

```text
error - emitted.dart:1598:32 - Undefined name 'price'. Try correcting the name to one that is defined, or defining the name. - undefined_identifier
error - emitted.dart:1611:26 - Undefined name 'price'. ... - undefined_identifier
error - emitted.dart:1889:32 - Undefined name 'price'. ... - undefined_identifier
error - emitted.dart:1902:26 - Undefined name 'price'. ... - undefined_identifier

  4 issues found.
```

**GREEN evidence (same command, post-fec4066b template build):**

```bash
dart test test/emission/dollar_field_name_escape_test.dart
```

```text
00:15 +3: zorphy#534 — a $-bearing field name is escaped everywhere (tearDownAll)
00:15 +3: All tests passed!
```

## Cycle 6 — companion lib/ change: hierarchy_resolver.dart unnecessary interpolation (674c27f7, #1707 analyze)

The same PR's analyze pass dropped a runtime-identical string interpolation in
`zorphy/lib/src/parser/hierarchy_resolver.dart:344` (the e007 diagnostic key).
This is the PR's other `lib/` change; RED was the analyze finding, GREEN is a
clean analyze.

**RED evidence (command run, output excerpted):**

```bash
dart analyze --fatal-infos
```

run against the pre-674c27f7 hierarchy_resolver.dart (reverted):

```text
info - lib/src/parser/hierarchy_resolver.dart:344:19 - Unnecessary use of string interpolation. Try replacing the string literal with the variable name. - unnecessary_string_interpolations
1 issue found.
```

**GREEN evidence (post-674c27f7):** `dart analyze --fatal-infos` reports no issues.
