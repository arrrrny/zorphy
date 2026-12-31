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
## Cycle 5 — RED then GREEN: remaining raw splices in the descriptor/boundary emitters (PR #1706)

Cycles 1–4 covered the fields/patch/mock emitters. This PR closes the residual raw
splashes in `entity_descriptor_generator/sections_a.dart` (`typeName`, the key-map
key, `_keySegment`) and `boundary_codec_emitter/toWireBody`/`fromWireBody`
(`discriminatorKey`/`discriminatorValue`, the ignored-field path). On the branch
these route through the canonical `escapedStringLiteral` helper
(`emission_name_helpers.dart`: pre-escapes `\` and `$`, passes `raw: false`), so a
`$`-bearing name is a properly escaped literal while an ordinary name stays
byte-identical to the raw-less form — the paired tests keep matching. This commit
also carries the analyze/format cleanups (`hierarchy_resolver` interpolation, the
builder_core/intermediate_patch/patch_collection_delta/indexes_class sites) and
the #1692 format fix.

**RED evidence (command run against the unfixed emitters — the fix stashed, HEAD
tree reverted — output excerpted):**

```bash
dart test test/emission/dollar_field_name_escape_test.dart
```

  → `00:12 +0 -3: Some tests failed.` — all three #534 behavior tests fail on the
raw-splice emitters, excerpt:

```text
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere no raw splice of a $-bearing field name survives
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere the composed library compiles clean under --fatal-infos
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing field name is escaped everywhere the emitted literals carry the escaped form
```

**GREEN evidence (command run, output excerpted):**

```bash
dart test test/emission/dollar_field_name_escape_test.dart \
  test/contract_test/raw_string_literal_guard_test.dart \
  test/emission/entity_descriptor_generator/sections_a_test.dart \
  test/emission/boundary_codec_emitter/towire_body_test.dart \
  test/emission/boundary_codec_emitter/fromwire_body_test.dart
```

```text
00:25 +31: All tests passed!
```

The helper `_escapedLiteral`/`_needsEscaping` pre-escapes via `dartStringContents`
only when the value carries `$`, `'` or `\`, and otherwise passes the plain content
with `raw: false` — so emitted output stays byte-identical to the raw-less form for
ordinary names (the paired tests keep matching) while a `$`-bearing name is a
properly escaped literal. `dart analyze` reports no issues and
`dart format --set-exit-if-changed` is clean over the tree.
