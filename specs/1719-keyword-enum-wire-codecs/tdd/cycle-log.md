# TDD Cycle Log — Issue #1719 (wire-aware enum boundary codecs)

Append-only evidence for the `zorphy/lib/src/emission/boundary_codec_emitter/`
+ parser change carried by `fix/issue-1719`. Companion to the regression suite
`zorphy/test/generation/keyword_enum_wire_codec_test.dart` and the wire matrix
`zorphy/test/release/wire_capability_matrix_test.dart` (the `enum` row comment
records the #1719 extension; the plain name-wire contract stays pinned there).

## The defect (#1719)

The boundary codec decoded every enum field and collection element by Dart
`Enum.name` (`ZorphyPatchWire.enumByName`) and encoded with `.name`, so a
keyword-escaped member with custom wire values (`LanguageCode.as$` wire `"as"`)
failed decode (no member named `as$`) and encoded as `"as$"` instead of `"as"`.
The fix makes the emitter use the enum's own wire codec (static
`fromWire(String)` + instance `toWire()`) when the enum declares both, and keeps
the name path for plain enums.

---

## Cycle 1 — RED: the regression test fails on the pre-fix emitter

**RED evidence** — the regression test run against the UNCHANGED emitter (lib
changes stashed) fails exactly for the reported reason:

The test builds a real fixture (`Kw` with `as$`/`is$`/`ok` wire values and a
`fromWire`/`toWire` codec, plus a plain `Plain` enum) through the shared-part
builder and runs a round-trip. Run against the UNCHANGED emitter (lib changes
stashed), the pre-fix behavior fails exactly for the reported reason:

- `dart test -j 2 test/generation/keyword_enum_wire_codec_test.dart`
  → `00:16 +0 -1: Some tests failed.`; excerpt:
  - `scalar decodes by wire value: FAIL: ... /lang expected one of: as$, is$, ok but got String ("as");`
  - `list elements decode by wire value: FAIL: ... /tags[0] ... got String ("as"); /tags[1] ... got String ("is");`
  - `map values ... FAIL: ... /labelByLang/as ... got String ("is");`
  - `enum map keys ... FAIL: ... /countByLang/as ... got String ("as"); /countByLang/is ... got String ("is");`
  - `plain name-wire enum still round-trips by name (AC2): OK` (negative control passes pre-fix — not a mask)
  - `unknown wire value is a named violation, not a throw: OK` (negative control)

## Cycle 2 — GREEN: the same test passes with the fix

- `dart test -j 2 test/generation/keyword_enum_wire_codec_test.dart`
  → `00:16 +1: All tests passed!` — all eight checks green (scalar `as`/`is`
  decode, encode writes `"as"`, list elements, map values, enum map keys, plain
  enum still by name, unknown wire value a named violation).
- Blast-radius slice (same run): `test/release/wire_capability_matrix_test.dart`
  (all groups incl. boundary codec / #1555 / #1018 / patch envelope / mock
  seeder), `test/runtime/enum_collection_patch_wire_test.dart`,
  `test/runtime/intent_emitter_evaluated_test.dart`,
  `test/generation/issue_1238_union_interface_wire_test.dart`,
  `test/generation/keyword_enum_wire_codec_test.dart` → `All tests passed!`
  (no plain-enum or patch-path regression).
- `dart analyze --fatal-infos` on the changed emitter/parser surface: clean.
- `dart format --set-exit-if-changed` on the touched paths: clean.