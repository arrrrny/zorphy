# TDD Test List — 1767: enum/barrel emitter named library declaration

Feature: the enum barrel emitter (`_updateEnumIndexFile` in
`zorphy/lib/src/cli/entity_creator/enum_helpers.dart`) must not emit a named
`library` declaration (`library enums;`) in the generated `enums/index.dart`
barrel. Dart 3.13+ flags named library declarations in re-export barrels as
`unnecessary_library_name`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | The enum barrel emits no named library declaration (regression test for `unnecessary_library_name`) | `zorphy/test/cli/entity_creator_emission_test.dart` — `enum barrel emits no named library declaration (unnecessary_library_name)` | DONE |
| 2 | The enum barrel is still emitted as a sorted Dart library with header comment and exports | `zorphy/test/cli/entity_creator_emission_test.dart` — `enum barrel is emitted as a sorted Dart library` | DONE |
| 3 | `emitLibrary` names the library only when a name is explicitly given (the fix removes the `name:` argument from the barrel call) | `zorphy/test/cli/generators/entity_template_generator_test.dart` — `emitLibrary names the library only when a name is given` | DONE |
| 4 | Enum helpers handle wire values, reserved words and blanks correctly | `zorphy/test/cli/entity_creator/enum_helpers_test.dart` — `createEnum handles wire values, reserved words and blanks` | DONE |
| 5 | The enum barrel lists only dart files in exports | `zorphy/test/cli/generators/entity_template_generator_test.dart` — `the enum barrel lists only dart files` | DONE |
