# 974 — test list

Every behavior is asserted by
`zorphy/test/support/project_validator_test_suite.dart`, invoked from both
registered homes (`test/cli/services/project_validator_test.dart` and
`test/runtime/project_validator_test.dart`).

| # | Behavior | Test | State |
|---|----------|------|-------|
| 1 | A scaffolded entity with `part '<name>.g.dart';` and that file present is clean | part directives and generated files | DONE |
| 2 | A source with `part '<name>.zorphy.dart';` and that file present is clean | part directives and generated files | DONE |
| 3 | One missing-part finding only when neither part is declared and neither file exists | part directives and generated files | DONE |
| 4 | A single existing generated file suppresses the missing report for the other name | part directives and generated files | DONE |
| 5 | Both generated files are reported missing when neither exists | part directives and generated files | DONE |
| 6 | Each existing generated file is checked for staleness independently | part directives and generated files | DONE |
| 7 | Unparseable sources fall back to part string search (single and double quotes) | part directives and generated files | DONE |
| 8 | `zorphy`/`zorphy_annotation` are accepted in either dependency section | pub dependencies | DONE |
| 9 | The section error is reported only when both sections are absent | pub dependencies | DONE |
| 10 | `zorphy_annotation` does not satisfy the `zorphy` check | pub dependencies | DONE |
| 11 | Fix hints carry no version literal (`^2.`/`^3.`) | pub dependencies | DONE |
| 12 | `build_runner` must be in `dev_dependencies` specifically | pub dependencies | DONE |
| 13 | Only non-generated `.dart` files count as scanned | scanned files | DONE |
| 14 | Missing source directories are skipped; nested files are found | scanned files | DONE |
| 15 | Every archetype decorator is recognised for the `$`-prefix check | archetype prefix | DONE |
| 16 | A prefixed annotation is recognised; a non-archetype annotation is not | archetype prefix | DONE |
| 17 | ZORPHY_E001 carries the exact file, line, column and fix | archetype prefix | DONE |
| 18 | ZORPHY_E006 is reported for getter/constructor/field/plus concatenations | concatenated principal key | DONE |
| 19 | A composite or non-symbol `principalKey` is not scalar | concatenated principal key | DONE |
| 20 | One component, repeated components and literal text are not reported | concatenated principal key | DONE |
| 21 | The key itself is not a candidate component | concatenated principal key | DONE |
