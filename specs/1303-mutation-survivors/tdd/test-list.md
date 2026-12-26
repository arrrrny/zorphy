# TDD Test List — 1303: mutation survivors killed across 30 source files

Feature: the paired mutation sweeps left undetected survivors across 30 zorphy
source files. This backfill records every mutant area this change killed
(RED = the mutation applied to the source made the paired test fail; GREEN =
the source restored and the test green) and the gaps that are documented, not
fixed.

The RED/GREEN evidence per area lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `inspect_commands.dart` / `update_commands.dart` — source and logic mutants (L36/L123/L169/L225 dir+`--source`, L55/L60/L83/L84 update logic) killed | `zorphy/test/cli/commands/inspect_commands_test.dart`, `zorphy/test/cli/commands/update_commands_test.dart` | DONE |
| 2 | `checks_indexes.dart` L153 and `checks_indexes_helpers.dart` L104 killed (L34 and/geq equivalent on valid input — documented gap) | `zorphy/test/cli/services/project_validator/checks_indexes_test.dart`, `zorphy/test/cli/services/project_validator/checks_indexes_helpers_test.dart` | DONE |
| 3 | `class_fragments.dart` L94 or/eq/if, L95 eq killed (L86 sentinel needs a 2-root sentinel fixture — documented gap) | `zorphy/test/emission/archetype_composer/class_fragments_test.dart` | DONE |
| 4 | `intent_emitter.dart` no-intents regression killed (L140 AND/OR needs a concrete non-intent leaf — documented gap) | `zorphy/test/emission/intent_emitter_test.dart` | DONE |
| 5 | `class_field_helpers.dart` L23 (both regex splits), L26, L33 (both AND/OR and ==/!=), L54/L55/L56 (AND/OR on List/Set/Map) killed (L23 `!(super)` equivalent — documented gap) | `zorphy/test/emission/polymorphic_class_emitter/class_field_helpers_test.dart` | DONE |
| 6 | `towire_body.dart` L34, L25 (both), L49, L51 (both), L156 killed | `zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart` | DONE |
| 7 | `encode_typeparams.dart` L39/L70/L90/L93/L94/L96/L100/L101/L102/L106/L114 killed (L143 needs a full-hierarchy emitCodec fixture — documented gap) | `zorphy/test/emission/boundary_codec_emitter/encode_typeparams_test.dart` | DONE |
| 8 | `collection_seeds.dart` L137 killed | `zorphy/test/emission/mock_fixture_emitter_test.dart` | DONE |

## Not covered by a test, and why

- `more_tools.dart` (17), `definitions.dart` (8), `seed_helpers.dart` (5),
  `creation_helpers.dart` (4) survivors are not yet classified — they need the
  full-ladder or per-mutant run; this backfill does not misclassify them
  (sources untouched).