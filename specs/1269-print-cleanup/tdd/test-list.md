# TDD Test List — 1269: no raw `print()` left in `zorphy/lib`

Feature: the polymorphic class emitter and the archetype parser report
non-fatal diagnostics through `package:logging` instead of `print`, and
`SelfUpdateCommand` writes its report to an injectable `StringSink`
(`output`, stdout by default) forwarded by the CLI runner.

The RED evidence for these rows lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A skipped named constructor is a `WARNING` on `zorphy.emission`, with the full diagnostic message | `zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart` (`a skipped named constructor is reported on the emission logger`) | DONE |
| 2 | A colliding variant factory is warned as a skipped member | `zorphy/test/emission/union_root_factories_and_statics_test.dart` (`a factory name that collides with an existing member is skipped`) | DONE |
| 3 | An unnamed body factory skipped against the generated const root is warned | `zorphy/test/emission/union_root_factories_and_statics_test.dart` (`an unnamed body factory does not collide with the const root`) | DONE |
| 4 | A dropped unnamed redirecting factory is a `WARNING` on `zorphy.parser` naming root and target | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` (`logs the unnamed redirect it drops, naming root and target`, `names an unnamed root as the literal $ in the diagnostic`) | DONE |
| 5 | A dropped redirect to a nameless target logs nothing | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` (`does not log when the dropped redirect targets a nameless class`) | DONE |
| 6 | `SelfUpdateCommand` writes its JSON output to the injected sink | `zorphy/test/cli/commands/update_commands_test.dart` (`--json ...` rows) | DONE |
| 7 | `SelfUpdateCommand` writes its text output to the injected sink | `zorphy/test/cli/commands/update_commands_test.dart` (text rows) | DONE |
| 8 | `SelfUpdateCommand` defaults its sink to stdout | `zorphy/test/cli/commands/update_commands_test.dart` (`defaults to stdout when no sink is injected`) | DONE |
| 9 | The declared dependency pins still match the pubspec (including `logging`) | `zorphy/test/release/dependency_constraints_unchanged_test.dart` | DONE |

## Verified outside a test

- `git grep "print(" zorphy/lib` returns no match, and no `avoid_print`
  suppression remains.
- `dart format --set-exit-if-changed .` and `dart analyze --fatal-infos` on
  the changed paths are clean.
