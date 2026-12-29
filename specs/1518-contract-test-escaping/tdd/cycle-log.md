# TDD cycle log — arrrrny/zorphy#1518 (contract-test $-interpolation)

**Feature**: fix(contract_test): raw-less literalString on user wireName/field
names emits live $-interpolation into generated contract tests.

**Scope**: `zorphy/lib/src/contract_test/` emitters (boundary_rows.dart,
sample_value_ast_builder.dart, ast_helpers.dart) + guard/golden tests under
`zorphy/test/contract_test/`. Out of scope: emission outside `contract_test/`,
`code_builder`, generated fixtures.

## What changed and why

`code_builder.literalString(raw: false)` escapes only `'` and `\n`, so a `$` in
a user wire name / Dart field name reached the generated contract test as live
interpolation (`undefined_identifier`) and the user's test failed to compile.
The fix escapes the null-row key via the shared `_string` helper and emits the
string/object samples with conditional raw escaping.

## **RED evidence** (pre-fix, unfixed emitters — captured before applying the fix)

Reproduced the issue's exact shape: a nullable string field with
`wireKey: r'$type'` (null-row key) and a string field named `price$cents`
(sample value). Generated the literals and analyzed them:

```
$ dart analyze --fatal-infos lib/probe.dart
8 issues found (exit 3): undefined_identifier for type / cents / b (live $-interpolation); const_initialized_with_non_constant_value
```

The emitted literals were the bare interpolations `'$type'`,
`'price$cents-alpha-0'`, `'price$cents-beta-1'`, `'a$b-alpha-0'` — the generated
contract test would not compile. The regression test
`test/contract_test/contract_test_escaping_test.dart` failed here for the same
reason (`undefined_identifier`, 6 issues) before the fix.

## **GREEN evidence** (post-fix)

After the fix, the same probe and the regression test:

```
$ dart analyze --fatal-infos lib/probe.dart
No issues found! (exit 0)
```

`dart test -j 2 test/contract_test/contract_test_escaping_test.dart` →
2/2 pass; the guard `raw_string_literal_guard_test.dart` passes (24 pinned
safe sites, fails on a reintroduced raw-less non-literal call); the paired
emitter tests pass including the new `$type` null-row and `price$cents` sample
assertions; `dart analyze --fatal-infos` on all touched paths →
`No issues found!`.

## Note on the sample-value fix (conditional raw, not unconditional)

The brief's implementation plan said `literalString(..., raw: true)` on the
four sample lines. Measured: unconditional `raw: true` makes code_builder emit
*raw* literals for ordinary (non-$) string/object samples too, which changes
the emitted source form for existing entities and breaks 9 pre-existing
`sample_value_ast_builder_test` assertions (verified: stashing the lib change
makes those 9 pass; with `raw: true` they fail). That violates the brief's own
guardrail "do not change the generated sample values — only their escaping" and
the green gate. The fix therefore uses conditional raw (`raw: value.contains($)
|| value.contains(\)`), mirroring the repo's #1077 precedent in
`mock_fixture_emitter/type_fit.dart:125`, so ordinary samples stay byte-identical
and only the `$`/`\` cases are escaped. The `boundary_rows.dart:118` key uses
the full-escaping `_string` helper (wire names are arbitrary).

## Pinned safe sites

The guard pins the 24 remaining raw-less `literalString(` call sites (no `raw:`
named argument) that are provably safe (fixed constants, int salts, slug/uuid/
path-derived values with no literal `$`/`\`). The five unsafe sites
(`boundary_rows.dart:118` now `_string`; `sample_value_ast_builder.dart` string/
object samples now conditional raw) are deliberately not pinned. A new raw-less
call fails the guard.

## Fixes round (review findings 1–2, head f1e2cbce + fixes)

Finding 1 (ast_helpers.dart:15): the `_string` doc said sample values are emitted
with unconditional `literalString(..., raw: true)`; the mechanism is conditional
`raw: needsRaw(value)` (true only when the value contains `$` or `\`). Reworded
to the conditional form, and the guard header's stale `:31/32/97/98` refs and
inaccurate "now pass `raw: true`" claim corrected to name `_stringSamplePair` and
the conditional raw.

Finding 2 (raw_string_literal_guard_test.dart:30): the line-number pin format
false-fails on any line added/removed above a pinned site (measured below, RED).
Replaced with content-based pins — `lib/path` + an 8-hex FNV-1a 32 fingerprint
of the pinned line's trimmed source text (Dart `String.codeUnits`, i.e. UTF-16
code units — a Python generator must hash UTF-16, not UTF-8, or lines containing
non-ASCII characters such as the `…` in helper_specs.dart:56 mismatch). The line
number is display data only; a change to a pinned call's own line still flips
its fingerprint and forces a deliberate re-pin.

**RED evidence (old line-number pins, false failure on a benign shift):** with
the pre-change guard and a scratch comment line inserted above the pinned
`descriptor_rows.dart:254` call (the call itself untouched and still safe):

```
dart test test/contract_test/raw_string_literal_guard_test.dart
→ 0/1: Some tests failed. (old pin `descriptor_rows.dart:254` missing and
  `:255` unexpected — a false failure caused only by the line shift)
```

**GREEN evidence (content-based pins, same shift):** re-ran the same shifted
tree with the new guard — `All tests passed!` — and a negative control (a
genuinely unsafe raw-less `literalString` with `$`) still fails the guard as
`unexpected`. Also green: `contract_test_escaping_test.dart` (2/2) and the
`ast_helpers_test.dart` mirror of the touched doc-comment file (4/4).
