# TDD cycle log — PR #1706 CI fix (branch `feat/issue-1703`)

Records the RED evidence for the `zorphy/lib` behaviors this PR's fix adds or
changes: restoring the zorphy#534 `$`-escaping in the emission emitters and the
`hierarchy_resolver.dart` analyze lint. The PR commit that opened this branch
had reverted the #534 escaping helper to raw `literalString`; this fix restores
it and clears the pre-existing analyze lint.

## 1. Emission emitters — #534 `$`-escaping restore (raw-literal regression)

The PR swapped the `escapedStringLiteral` helper (which pre-escapes `$` per the
#534 contract, so `'\$price'` survives and ordinary names stay byte-identical)
for raw `literalString` in `emission_name_helpers.dart`,
`entity_descriptor_generator/sections_a.dart` and
`boundary_codec_emitter/{from,towire}_body.dart`. That left `$` live in emitted
literals, breaking every #534 contract. Restoring the helper fixes the emitted
literals for `$`-bearing field names.

**RED evidence (test failure):**

Command, run on the pre-fix tree (the PR branch):

```
dart test test/emission/dollar_field_name_escape_test.dart
```

Output (pre-fix, failing):

```
→ 00:00 +0 -3: Some tests failed.

Failing tests:
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — a $-bearing
    field name is escaped everywhere the emitted literals carry the escaped form
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — ... no raw
    splice of a $-bearing field name survives
  test/emission/dollar_field_name_escape_test.dart: zorphy#534 — ... the composed
    library compiles clean under --fatal-infos
```

After restoring the helper (this PR):

```
dart test test/emission/dollar_field_name_escape_test.dart
→ 00:00 +3: All tests passed!
```

## 2. `lib/src/parser/hierarchy_resolver.dart` — unnecessary string interpolation

`final key = '${m?.group(1) ?? d.message}';` triggered
`unnecessary_string_interpolations` (an error under the repo's analysis
options). Replacing the interpolation with the variable is behavior-identical
(the interpolated string and the expression produce the same `String`).

**RED evidence (analyze):**

Command, run on the pre-fix tree:

```
dart analyze
```

Output (pre-fix, non-zero — the error the fix clears):

```
  info - lib/src/parser/hierarchy_resolver.dart:344:19 - Unnecessary use of
  string interpolation. Try replacing the string literal with the variable
  name. - unnecessary_string_interpolations
  ...
  7 issues found.
```

After the fix:

```
dart analyze
→ No issues found!
```