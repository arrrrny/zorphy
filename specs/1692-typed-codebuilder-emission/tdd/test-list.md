# TDD test list — 1692: convert raw `Code(...)` residuals to typed `code_builder` AST

The increment converts convertible raw `Code(` residuals in the named emission
files to typed `code_builder` 4.13.0 nodes and keeps the emitted output
byte-identical (the boundary/descriptor goldens are the oracle). Irreducible
sites (runtime-interpolated strings, String-seam/helper contracts in unnamed
files, `Parameter.defaultTo`, formatting-drift blocks) stay and are named per
file in `zorphy/test/emission/raw_code_conversion_guard_test.dart`. Full
per-cycle evidence is in `tdd/cycle-log.md`.

| # | Behavior | Test file | State |
|---:|---|---|---|
| 1 | The conversion guard pins the irreducible residual counts per emission file: `towire_body.dart` 4 (line 29 runtime interpolation; lines 110/116/133 blocked on the unnamed `encode.dart` `_wireExpression` String helper), `fromwire_body.dart` 24, `sections_a.dart` 5 (85 fieldDescriptor String-seam, 140 `_validateKeyBody` helper in unnamed `key_helpers.dart`, 191 `_keySegmentBody` runtime interpolation, 215/254 formatting-deferred) | `zorphy/test/emission/raw_code_conversion_guard_test.dart` | green (guard passes at the pinned irreducible counts) |
| 2 | The total raw-`Code(` ratchet across the emission files stays ≤ 270 as conversions land | `zorphy/test/emission/raw_code_ratchet_test.dart` | green (ratchet green after each cycle) |
| 3 | `towire_body.dart` line 70: the baked `schemaVersion` write emits `map['schemaVersion'] = <n>;` from a typed `literalNum` assign — behavior identical, emitted text byte-identical | `zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart` | green (paired tests incl. "schemaVersion > 1 with no declared field writes the envelope") |
| 4 | `fromwire_body.dart` lines 208/275: the else-arm `rawMap` assignment and the ignored-field `violations.add(FieldViolation(...))` invoke are typed nodes — behavior identical, emitted text byte-identical (line 32 dispatch `tag` reverted as formatting-drift) | `zorphy/test/emission/boundary_codec_emitter/fromwire_body_test.dart` | green (paired tests pass; line-32 revert restored the dispatch golden) |
| 5 | `sections_a.dart` line 100: the `principalKeyField` getter body is `principalKeyFields.single` via `refer(...).property('single').returned.statement` — descriptor emission byte-identical | `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart` | green (19 paired tests incl. `keyDigestOf` and the `_descriptorSectionsA` body test) |
| 6 | The boundary codec goldens (32/32, incl. the schemaVersion-envelope golden) stay byte-identical after the `towire_body`/`fromwire_body` conversions | `zorphy/test/golden/boundary_codec_golden_test.dart` | green (32/32 after cycles 1–2) |
| 7 | The entity/value descriptor goldens (21/21) stay byte-identical after the `sections_a` conversion | `zorphy/test/golden/entity_and_value_golden_test.dart` | green (21/21 after cycle 3) |

## Verification pass

The per-cycle commands that proved each row are recorded in `tdd/cycle-log.md`
(cycles 1–3: guard GREEN at the pinned counts, ratchet GREEN ≤ 270, paired
tests green, goldens byte-identical, `dart analyze` and `dart format` clean).
Remaining sections_a sites are named in the guard as irreducible or
formatting-deferred, and line 32 of `fromwire_body.dart` is deferred as
formatting-drift, not API-absence.

## Not in this PR

The irreducible String-seam/helper contracts and `Parameter.defaultTo` blocks
stay raw by design; the formatting-deferred `sections_a` sites (215/254) and
the `fromwire_body.dart` line 32 dispatch formatting wait for a clean typed
rebuild verified against the descriptor goldens.