# TDD Test List — 1303: mutation survivors

Feature: kill the mutants the fast paired sweep found across 30 zorphy source
files with paired assertions; document equivalent mutants and fixture gaps
(#1303). Test-only changes; no source behavior was reshaped.

## Acceptance behaviors → tests

| # | Behavior | Test file / commit | Status |
|---:|---------|-------------------|--------|
| 1 | `inspect_commands.dart` / `update_commands.dart` dir and update-logic mutants killed | paired command tests (f474a21c) | DONE |
| 2 | `checks_indexes.dart` L153 and `checks_indexes_helpers.dart` L104 killed | paired index tests (30d496d1) | DONE |
| 3 | `class_fragments.dart` L94/L95 or/eq/if killed | paired class-fragment tests (a45acca5) | DONE |
| 4 | `intent_emitter.dart` no-intents regression test | `test/emission/intent_emitter_test.dart` (8f8b3894) | DONE |
| 5 | `class_field_helpers.dart` regex/`||`/`&&` mutants killed | paired field-helper tests (f1457170) | DONE |
| 6 | `towire_body.dart` L34/L25/L49/L51/L156 killed | paired toWire tests (199d4dd7) | DONE |
| 7 | `encode_typeparams.dart` L39–L114 mutants killed | paired typeparam tests (2f65f110) | DONE |
| 8 | `collection_seeds.dart` L137 killed | paired seed test (8dc7d0fa) | DONE |
| 9 | Equivalent mutants (`checks_indexes_helpers` L34, `class_field_helpers` L23, `node_reader_types` L171) documented, not claimed killed | this list + `cycle-log.md` | DOCUMENTED |
| 10 | Fixture-limited gaps (`intent_emitter` L140, `encode_typeparams` L143, `class_fragments` L86, `variant_scanner` L62/L66) documented | this list + `cycle-log.md` | DOCUMENTED |

Full survivor/equivalence inventory: `specs/1303-mutation-survivors/tdd/cycle-log.md`.
