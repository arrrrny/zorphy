# Spec #1303 — the mutation survivors: TDD cycle log

Mutation run https://github.com/arrrrny/zorphy/actions/runs/51387145746
(job 158980314746) left undetected survivors across 30 zorphy source files.
This log records every mutant this change killed (RED = the mutation applied
to the source made the paired test fail; GREEN = the source restored and the
test green) and every survivor that is equivalent on valid input or needs a
fixture the emitter cannot produce validly. No whole-repo sweep was run — the
fast paired classification + hand-applied per-mutant pairs are the evidence.

Test-only changes: every fix below adds an assertion to an existing paired test.
No source behaviour was reshaped (the sources were already correct); the
mutants were killed by missing coverage. `dart analyze` and `dart format` are
clean on the touched files.

---

## Killed this change (paired test gained an assertion that fails under the mutant)

- `inspect_commands.dart` / `update_commands.dart` — 10 mutants (L36/L123/L169/L225
  dir+`--source`, L55/L60/L83/L84 update logic). Commit f474a21c.
- `checks_indexes.dart` L153, `checks_indexes_helpers.dart` L104 — committed
  30d496d1. (L34 and/geq are equivalent on valid input — see below.)
- `class_fragments.dart` L94 or/eq/if, L95 eq — committed a45acca5.
- `intent_emitter.dart` — no-intents regression test committed 8f8b3894
  (L140 and_0 needs a concrete non-intent leaf the resolver does not mark as a
  concrete leaf — see gaps).
- `class_field_helpers.dart` L23 (both regex splits), L26, L33 (both
  ||/and and ==/!=), L54/L55/L56 (&&->|| on List/Set/Map) — committed
  f1457170. (L23 `!(super)` is equivalent on valid input — see gaps.)
- `towire_body.dart` L34, L25 (both), L49, L51 (both), L156 — committed
  199d4dd7.
- `encode_typeparams.dart` L39, L70, L90, L93 (all), L94 (all), L96, L100
  (both), L101, L102 (both), L106, L114 — committed 2f65f110. (L143 needs a
  full-hierarchy `emitCodec` fixture — see gaps.)
- `collection_seeds.dart` L137 — committed 8dc7d0fa.

## Equivalent on valid input (documented, per #1308 L318 precedent)

- `checks_indexes_helpers.dart` L34 and/geq — the guards hold on every valid
  input; no test can distinguish them without an invalid-input fixture.
- `class_field_helpers.dart` L23 `!(super)` — the added regex alternative only
  differs on a ` super ` separator, which the emitter cannot emit as a valid
  type-parameter declaration (a `super` bound crashes the formatter).
- `node_reader_types.dart` L171 — the `||`/`&&` type-arguments guard agree on
  every well-formed resolved `InterfaceType` written text (bare name = no `<`/
  no `>`; well-formed generic = has `<`/ends `>`); the differing cases need
  malformed written text valid declarations do not produce.

## Needs a fixture the emitter cannot produce / broader harness (not killed)

- `intent_emitter.dart` L140 `&&`->`||` — needs a concrete non-intent archetype
  leaf the resolver does not currently mark as a concrete leaf (the
  entity/plain-class probes showed no such reachable input).
- `encode_typeparams.dart` L143 (`_known` root walk) — needs a full
  `emitCodec` hierarchy fixture (the paired seam is `wireExpression`-only and
  does not reach `_known`).
- `class_fragments.dart` L86 (sentinel `&&`->`||`) — needs a 2-root hierarchy
  where both roots need a sentinel; the entity-nullable probe produced 0
  sentinels, so `needsSentinel` is not reachable by that fixture.
- `variant_scanner.dart` L62/L66 (`_splitArgs` bracket/comma) — need a
  variant default-value/factory-body retargeting fixture with a bracket-comma
  argument; the broad paired test does not exercise `_retargetVariantCall`.

## Not yet classified within budget (no-pair files; slow integration test target)

`more_tools.dart` (17), `definitions.dart` (8), `seed_helpers.dart` (5),
`creation_helpers.dart` (4) — the fast paired sweep needs slow integration test
files (mcp/entity-creator) and hit the per-file cap / NO REPORT, so their
genuine survivors are unknown here. They are in the issue list and need the
full-ladder or per-mutant run to classify; this change did not misclassify
them (sources untouched).

## Not done (no source change, gap documented)

- The no-pair files above are not misclassified but their survivors are not
  confirmed killed by this change's tests; the full-ladder ratchet must re-run
  them.
