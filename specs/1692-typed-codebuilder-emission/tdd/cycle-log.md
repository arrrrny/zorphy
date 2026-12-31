# Cycle Log — 1692: convert raw `Code(...)` residuals to typed `code_builder` AST

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-31. Issue: arrrrny/zorphy#1692 (follow-up for PR #1659; parent
#1580 criterion 1). The increment converts the convertible raw `Code(`
residuals in the named emission files to typed `code_builder` 4.13.0 nodes and
keeps the emitted output byte-identical (the boundary/descriptor goldens are the
oracle). Irreducible sites (runtime-interpolated strings, String-seam/helper
contracts in unnamed files, `Parameter.defaultTo`, formatting-drift blocks) stay
and are named per file in
`zorphy/test/emission/raw_code_conversion_guard_test.dart`.

---

## Cycle 1 — towire_body.dart: the baked `schemaVersion` write converts (line 70)

**Test-first step.** Added the migration guard
`zorphy/test/emission/raw_code_conversion_guard_test.dart`, asserting the
irreducible remaining count for `towire_body.dart` is 4 (line 29 runtime
interpolation; lines 110/116/133 blocked on the unnamed `encode.dart`
`_wireExpression` String helper), before any production change.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/raw_code_conversion_guard_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `Expected: <4>`
  - `Actual: <5>`
  - `towire_body.dart raw Code( count is 5, expected 4 irreducible`

**GREEN step.** `zorphy/lib/src/emission/boundary_codec_emitter/towire_body.dart`:
converted line 70 from `body.add(Code("map['schemaVersion'] = ${node.schemaVersion};"))`
to `refer('map').index(literalString('schemaVersion')).assign(literalNum(node.schemaVersion)).statement`.

**GREEN evidence (same command):**

- `cd zorphy && dart test -j 2 test/emission/raw_code_conversion_guard_test.dart test/emission/raw_code_ratchet_test.dart test/emission/boundary_codec_emitter/towire_body_test.dart`
  → `00:14 +12: All tests passed!` (guard GREEN at 4, ratchet GREEN ≤ 270,
  all 12 paired `towire_body` tests green — including
  "schemaVersion > 1 with no declared field writes the envelope").
- `cd zorphy && dart test -j 2 test/golden/boundary_codec_golden_test.dart`
  → `00:00 +32: All tests passed!` (32/32 boundary goldens byte-identical,
  incl. the schemaVersion-envelope golden and the
  "acceptance: zero toggles, code_builder only" checks).
- `dart analyze` on the touched files → `No issues found!`;
  `dart format --output=none --set-exit-if-changed` → clean.

**Blast radius (this slice):** the paired test
`zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart`, the boundary
goldens (`test/golden/boundary_codec_golden_test.dart`), and
`test/emission/raw_code_ratchet_test.dart` (total must stay ≤ 270).
