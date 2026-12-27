# Cycle Log — 1397: pre-existing reds blocking PR #1391 merge

Issue: arrrrny/zorphy#1397. Externalized remediation for the blocked merge
task 951167ab-e238-44dd-ba02-df463d8eb066 (PR #1391 blocked by pre-existing
reds on the base). Two reds, fixed at their source.

---

## RED 1 — unused_element on a dead `boundT` helper in the generated intent part (intent emitter)

Before the fix, regenerating `zorphy/example` with the base emitter and
analyzing the generated part with the `.zorphy.dart` exclusion removed (the
PR #1391 merge-result state) reported:

```
$ dart analyze --fatal-infos lib/v3_archetypes/v3_archetypes.zorphy.dart
warning - v3_archetypes.zorphy.dart:13150:31 - The declaration 'boundT'
isn't referenced. Try removing the declaration of 'boundT'. - unused_element
1 issue found.
```

Root cause: `zorphy/lib/src/emission/intent_emitter/decode.dart`,
`_dispatchDecodeBody`, declared a `boundT` boundary helper for a generic leaf
routed through the leaf's own `descriptorFor`, but that branch binds the plain
decoder inline (`decodeT: (wire) => decodeT(wire) as T`) — the helper was
never referenced, so the generated part carried dead code and failed
`dart analyze --fatal-infos`.

Regression test: `zorphy/test/emission/intent_emitter/decode_test.dart`.
On the base emitter it FAILS with the same `unused_element` on `boundT`; with
the fix it passes (part analyzes clean under `--fatal-infos` with the exclusion
removed, the inline closure and presence check are kept, and routing a generic
leaf through the root still decodes and round-trips).

## GREEN 1

```
$ dart test -j 2 test/emission/intent_emitter/decode_test.dart
00:17 +3: All tests passed!          # with the fix
# base emitter: +2 -1, the analyze test fails on unused_element boundT
```

Existing intent-emitter slices stay green (no behavior change):
`test/emission/intent_emitter/` (16), `test/emitters/intent_emitter_test.dart`
(10, incl #998), `test/runtime/intent_descriptor_generic_test.dart` +
`test/runtime/intent_emitter_evaluated_test.dart` (18, incl #998 routing).

Regenerated `zorphy/example` with the fixed emitter: with the exclusion
removed the generated `v3_archetypes.zorphy.dart` has no dead `boundT`
(the remaining 4 crosslib errors are #1383, which PR #1391 fixes — out of
scope for this chore).

## RED 2 — unnecessary_import in the emitter-smoke fixture

Before the fix, `bash scripts/check_downstream_compat.sh` phase 2 reported:

```
info - zuraffa_shapes.dart:1:8 - The import of
'package:zorphy_annotation/zorphy_annotation.dart' is unnecessary because all
of the used elements are also provided by the import of
'package:zuraffa_core/zuraffa_core.dart'. - unnecessary_import
1 issue found.
```

Root cause: `scripts/emitter_smoke/shapes.dart` imported `zorphy_annotation`
redundantly — `zuraffa_core` re-exports those elements, so the fixture's
direct annotation import was dead. Dropped it (import alignment); the fixture
still resolves the annotations through `zuraffa_core` (and the probe's
`zorphy_annotation` path override still supplies the candidate).

## GREEN 2

```
$ bash scripts/check_downstream_compat.sh
OK: candidate zorphy_annotation 3.11.6 compiles zuraffa_core 8.0.0-dev.68 (pub.dev)
wire contracts: OK
OK: candidate zorphy 3.11.6 emitter smoke generated, analyzed and wire-checked zuraffa_core-shaped archetypes
EXIT=0
```

Also: `dart analyze` on `decode.dart` → `No issues found!`; `dart format
--set-exit-if-changed` clean on the changed Dart files.