# TDD Cycle Log — 1572: preserve the decoder diagnostic in `ZorphyWireCodecTable.decodeWireResult` & reject a null map key

Scope: `zorphy_annotation/lib/src/wire_codec_table.dart` (both `decodeWireResult`
catch sites + new `_decoderDiagnostic` helper); `zorphy_annotation/lib/src/patch_wire/wire_value.dart`
(`_mapKeyOf` null rejection) and doc updates in `zorphy_annotation/lib/src/patch_wire.dart`
(`mapKeyOf` facade doc); paired tests `zorphy_annotation/test/wire_codec_table_test.dart`
and `zorphy_annotation/test/patch_wire/wire_value_test.dart`.

## Cycle 1 — **RED evidence**: the reported defects reproduce on the unfixed tree

Command (unfixed tree; the RED test commit `aaa043f6` carries tests only — no lib change):
```
dart test -j 2 test/wire_codec_table_test.dart test/patch_wire/wire_value_test.dart
```
→ `00:00 +36 -5: Some tests failed.` with, e.g.:
```
test/wire_codec_table_test.dart: #1572 — ... an Exception from a value-only decode carries its type and message [E]
  Expected: contains 'Exception'
    Actual: 'decoder threw'
test/patch_wire/wire_value_test.dart: ZorphyPatchWire.mapKeyOf refuses a null key ... (AC2) [E]
  Expected: throws <Instance of 'ArgumentError'> ...
    Actual: <Closure: () => String> Which: returned 'null'
```
(4 codec tests fail with `Actual: 'decoder threw'` — the swallowed, detail-less error — and the null-rejection test fails with `returned 'null'` — the null/'null' conflation. The negative control and all pre-existing tests pass.)

## Cycle 2 — GREEN: the fixes land; every acceptance item is covered

Fixes: a new `_decoderDiagnostic` helper and `on Object catch (e)` in both
`decodeWireResult` catch sites — the throwable's runtimeType + clipped message
now fill `FieldViolation.actual` instead of the constant `'decoder threw'`, so
an `Error` such as `TypeError`/`StateError` is captured with its type (not
swallowed silently) while the table stays total and fail-closed (it never
throws); `_mapKeyOf` rejects a null key with an `ArgumentError` instead of
spelling it like the string `"null"`; doc updates in `wire_codec_table.dart`,
`patch_wire.dart`, `wire_value.dart`.

Commands + results:
```
dart test -j 2 test/wire_codec_table_test.dart test/patch_wire/wire_value_test.dart
  → 00:00 +46: All tests passed!
dart test -j 2 test/patch_wire_test.dart test/patch_collections_test.dart test/wire_codec_table_test.dart
  → 00:00 +60: All tests passed!
dart test -j 2 test/patch_wire/
  → 00:00 +36: All tests passed!
dart analyze --fatal-warnings            # zorphy_annotation package
  → No issues found!
dart format --output=none --set-exit-if-changed <touched lib+test paths>
  → clean (exit 0)
bash scripts/check_test_pairing.sh
  → OK — baseline clean and shrank-only
```

## Acceptance parity (1:1 with the issue's checklist, §2b)

- [x] Failed codec decodes surface actionable error context without swallowing `Error`s silently. — both `decodeWireResult` catch sites now carry `_decoderDiagnostic(e)` (runtimeType + clipped message) in `FieldViolation.actual`; RED `Actual: 'decoder threw'` → GREEN `contains('Exception')` / `contains('StateError')` for Exception and Error on both the value-only and decodeResult paths; table still fail-closed (no throw). (`wire_codec_table.dart`, `test/wire_codec_table_test.dart` #1572 group.)
- [x] `_mapKeyOf` handles `null` vs `'null'` explicitly and is covered by unit tests. — `_mapKeyOf` throws `ArgumentError` for a null key (no JSON spelling; would collide with the string `"null"`); the stale `mapKeyOf<int?>(null)=='null'` expectation was replaced by a rejection test asserting `String? null` and `int? null` throw and `String? 'null'` still spells `'null'`. RED `returned 'null'` → GREEN `throwsArgumentError`. (`wire_value.dart`, `test/patch_wire/wire_value_test.dart`.)

## Cycle 3 — **RED evidence** → **GREEN**: fail-closed hardening for a throwable whose `toString()` throws (PR #1639 review finding on `_decoderDiagnostic`)

Scope: `zorphy_annotation/lib/src/wire_codec_table.dart` (`_decoderDiagnostic` render guarded; doc comment updated); paired test `zorphy_annotation/test/wire_codec_table_test.dart` (two new `#1572` hardening tests, one per `decodeWireResult` catch site).

### **RED evidence** — the defect reproduces on the unfixed head `b287f852` (helper still interpolates `${e.runtimeType}: $e` unguarded)

Command (unfixed tree; the two hardening tests added, lib not yet fixed):
```
dart test -j 2 test/wire_codec_table_test.dart --name "AC1 hardening"
```
→ `00:00 +0 -2: Some tests failed.` — both new tests fail with the throwable escaping the catch:
```
  Bad state: toString boom
  test/wire_codec_table_test.dart 34:24  _ThrowingToString.toString
  dart:core  _StringBase._interpolate
  package:zorphy_annotation/src/wire_codec_table.dart 264:16  _decoderDiagnostic
  package:zorphy_annotation/src/wire_codec_table.dart 248:21  ZorphyWireCodecTable.decodeWireResult   # value-only catch site
  package:zorphy_annotation/src/wire_codec_table.dart 220:23  ZorphyWireCodecTable.decodeWireResult   # decodeResult catch site
```
The table throws instead of returning `BoundaryErr` — the documented total/fail-closed contract (and the helper's own "it never throws" doc) is violated for a throwable with a throwing `toString()`.

### GREEN — the guarded helper lands; both hardening tests and the whole paired file pass

Fix: `_decoderDiagnostic` renders `${e.runtimeType}: $e` inside a nested `try`/`on Object` and returns the bounded fallback `'decoder threw'` when the throwable's own rendering throws, so the throw never escapes the catch; the normal detailed path is untouched and the doc comment is updated. Both new tests assert the fallback literal and the never-throws behavior — killing removal of the guard, a narrowed `on` clause, and a fallback-literal mutation (mutation scope, AGENTS.md rule 4.4).

Commands + results:
```
dart test -j 2 test/wire_codec_table_test.dart --name "AC1 hardening"
  → 00:00 +2: All tests passed!
dart test -j 2 test/wire_codec_table_test.dart
  → 00:00 +21: All tests passed!
dart analyze --fatal-warnings            # zorphy_annotation package
  → No issues found!
dart format --output=none --set-exit-if-changed <touched lib+test paths>
  → clean (exit 0)
```

Sliced: ran the finding-named tests (`--name "AC1 hardening"`) + the full paired `wire_codec_table_test.dart`; caller-grep (`git grep -l decodeWireResult -- zorphy_annotation/test/`) returns only the paired file; package-wide `dart analyze --fatal-warnings` clean; format clean. Full suite + mutation sweep deferred to the merge gate (the changed branch/literals are asserted by the two new tests; the file is in `zorphy/mutation-scope.xml`).