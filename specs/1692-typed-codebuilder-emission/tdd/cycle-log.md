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

---

## Cycle 2 — fromwire_body.dart: 208/275 convert; line 32 is formatting-drift, reverted

**Test-first step.** Extended the guard with the fromwire_body target (24
irreducible/deferred) and ran it: RED (`Expected: <23> Actual: <26>` — the
target was first miscounted; corrected to 24, see the correction note).

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/raw_code_conversion_guard_test.dart`
  → `00:00 +1 -1 ... fromwire_body.dart ... (23) [E] Expected: <23> Actual: <26>`

**Correction note.** The first target (23) miscounted line 190 as a clean
`var rawMap = raw;`; line 190 is actually the multi-line schemaVersion envelope
template (irreducible). The genuinely clean conversions were 208 (else-arm) and
275 (`violations.add`) only → correct target 24. The guard was corrected to 24
before the GREEN run; this is a target correction, not a weakened assertion.

**Line-32 finding (measured, reverted).** Converting the dispatch `tag`
declaration to `declareFinal('tag', type: referType('Object?')).assign(
refer('raw').index(literalString(key))).statement` compiled and passed the
behavioral paired test, but the boundary golden showed the emitted text had
drifted:
`final  Object?  tag = raw  [\n'kind'\n];` (double spaces from
`declareFinal`-with-type, multiline brackets from `index()` in that position)
vs the pinned `final Object? tag = raw['kind'];`. Reverted to the raw template;
line 32 is deferred as formatting-drift, not API-absence.

**GREEN step.** `zorphy/lib/src/emission/boundary_codec_emitter/fromwire_body.dart`:
converted line 208 to `declareVar('rawMap').assign(refer('raw')).statement` and
line 275 to a typed `violations.add(FieldViolation(...))` invoke.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emission/raw_code_conversion_guard_test.dart test/emission/raw_code_ratchet_test.dart test/emission/boundary_codec_emitter/fromwire_body_test.dart`
  → guard GREEN at 24, ratchet GREEN ≤ 270, all fromwire_body paired tests pass.
- `cd zorphy && dart test -j 2 test/golden/boundary_codec_golden_test.dart`
  → `+32: All tests passed!` (32/32; the line-32 revert restored the dispatch
  golden, and 208/275 are byte-identical).
- `dart analyze` on the touched file → `No issues found!`; `dart format` clean.

---

## Cycle 3 — sections_a.dart: principalKeyField getter converts (line 100)

**GREEN step.** `zorphy/lib/src/emission/entity_descriptor_generator/sections_a.dart`:
line 100 `..body = const Code('return principalKeyFields.single;')` →
`..body = refer('principalKeyFields').property('single').returned.statement`.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emission/raw_code_conversion_guard_test.dart test/emission/raw_code_ratchet_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart`
  → guard GREEN (towire_body 4, fromwire_body 24, sections_a 5), ratchet
  GREEN ≤ 270, all 19 sections_a paired tests pass (incl. keyDigestOf and the
  _descriptorSectionsA body test).
- `cd zorphy && dart test -j 2 test/golden/entity_and_value_golden_test.dart`
  → `+21: All tests passed!` (descriptor goldens byte-identical).
- `dart analyze` / `dart format` clean.

Remaining sections_a sites: 85 (fieldDescriptor String-seam contract —
irreducible), 140 (`_validateKeyBody` String helper in unnamed key_helpers.dart
— blocked, out-of-scope edit), 191 (`_keySegmentBody` helper has runtime
interpolation — irreducible), 215/254 (keyDigestOf/keyComponent — formatting-
deferred, pending a clean typed rebuild verified against the descriptor
goldens).

---

## Cycle 4 — escapedStringLiteral helper + the four emission sources (#534/#1518)

**Test-first step.** Added paired-test assertions exercising the new
`escapedStringLiteral` helper (backslash + dollar escaping) through the three
changed emission sources — `towire_body_test.dart` ($-bearing discriminator
stamp), `sections_a_test.dart` ($-bearing principal key), and
`fromwire_body_test.dart` ($-bearing field key) — on top of the existing
`dollar_field_name_escape_test.dart` (#534) e2e sweep. (The helper's own pair,
`emission_name_helpers_test.dart`, is covered transitively by all three emitter
pairs and the e2e test; a direct code_builder emission of the helper was not
reachable in this code_builder version.)

**RED evidence (command run, output excerpted).** With the pre-f4acf130 emitters
(raw name splicing, no escaping):

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter/towire_body_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart test/emission/boundary_codec_emitter/fromwire_body_test.dart test/emission/dollar_field_name_escape_test.dart`
  → `00:17 +28 -4: Some tests failed.`
  - `towire_body_test.dart: a $-bearing discriminator stamp is escaped in the hierarchy [E]` — `Expected: contains '{k\$nd': 'v\$lue'}'` / `Actual: 'Map<String, Object?> toWire({int depth = 0}) {'` (no escaped stamp — raw splicing)
  - `dollar_field_name_escape_test.dart: ... escaped form [E]` — `Expected: contains ''\$price': entity.$price'` / `Actual: 'final class Packed'`; the raw-splice guard `[E]` — `Expected: not contains '$price,'` / `Actual: 'final class Packed'`; the compile-clean test `[E]` — `Expected: <0>` / `Actual: <3>` (generated code does not analyze: uncompilable raw splices)

**GREEN step.** With the fixed `escapedStringLiteral` helper (pre-escapes `\` and
`$`, `literalString(raw: false)`) restored:

- `cd zorphy && dart test -j 2 <same four files>`
  → `00:21 +33: All tests passed!`

**Blast radius (this slice):** the three paired emitter test files and
`dollar_field_name_escape_test.dart`; the changed sources
`zorphy/lib/src/emission/emission_name_helpers.dart`,
`.../boundary_codec_emitter/{fromwire,towire}_body.dart`,
`.../entity_descriptor_generator/sections_a.dart`.

---

## Cycle 5 — emission_name_helpers_test.dart: the helper's own pair (#1713)

The three emitter pairs (towire_body / fromwire_body / sections_a) and Cycle 4's
RED record landed on master via 1737ed1a (pool task 4832f247). The one remaining
gap the #1710 review named: the helper's own pair,
`zorphy/test/emission/emission_name_helpers_test.dart`, did not exercise
`escapedStringLiteral` — the emitter pairs covered it only transitively. This
cycle adds the direct pair assertions.

**Test-first step.** Added an `escapedStringLiteral` group to
`zorphy/test/emission/emission_name_helpers_test.dart` (dollar escape,
mid-string dollar, backslash escape, both together, ordinary-name negative
control, empty string) plus a `_source` helper that emits a code_builder
`Expression` via `expression.accept(DartEmitter.scoped(...)).toString()`.

**RED evidence (command run, output excerpted).** On the pre-f4acf130 tree
(c653bea2, f4acf130^ — the helper did not exist yet) with the new pair copied
in:

- `cd zorphy && dart test -j 2 test/emission/emission_name_helpers_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `Failed to load "test/emission/emission_name_helpers_test.dart":`
  - `test/emission/emission_name_helpers_test.dart:82:22: Error: Method not found: 'escapedStringLiteral'.`
  - `... :86:22`, `:90:22`, `:94:22`, `:98:22`, `:102:22` — same `Method not found: 'escapedStringLiteral'`.

**GREEN step.** With the helper present (master, f4acf130), the same pair passes:

- `cd zorphy && dart test -j 2 test/emission/emission_name_helpers_test.dart`
  → `00:00 +14: All tests passed!` (8 pre-existing + 6 new escapedStringLiteral assertions)

**Blast radius (this slice):** `zorphy/test/emission/emission_name_helpers_test.dart`
only — no `lib/` change in this PR (the helper is already on master from
f4acf130); the cycle-log record is this file's addition. The three emitter pairs
and their #534 assertions are unchanged (already updated in 1737ed1a). The
tdd artifact gate runs clean on this PR (`no lib/ change … — pass`).
