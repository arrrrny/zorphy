# 974 — `zorphy validate` agrees with `zorphy create`

Issue: arrrrny/zorphy#979.

## Problem

A project that `zorphy create` scaffolded and `dart run build_runner build`
completed is reported as broken by `zorphy validate`:

- `_checkPartDirectives` only accepts `part '<name>.zorphy.dart';`, while
  `create` emits `part '<name>.g.dart';` and the builder writes exactly that
  file. The same project is then also reported for a missing
  `<name>.zorphy.dart`.
- `_checkPubDependencies` reads only `dependencies`, so the dev-time generator
  declared in `dev_dependencies` (what `create` scaffolds) reads as absent.
- The fix hints name `zorphy: ^2.0.0` / `zorphy_annotation: ^2.0.0`, a version
  line AGENTS.md forbids.

## Fix

`zorphy/lib/src/cli/services/project_validator.dart` only:

1. The part check accepts either spelling and complains (once) only when
   neither part is declared and neither file exists.
2. The generated-file check treats the two names as one output: a source with
   either file is not reported missing the other; a source with neither is
   reported for both.
3. The dependency check reads `dependencies` and `dev_dependencies`; a missing
   section is reported only when neither exists; hints carry no version
   literal.

## Test homes

AGENTS.md rule 9 pairs the source with
`zorphy/test/cli/services/project_validator_test.dart`; the mutation sweep's
test target is `test/runtime`, so `zorphy/test/runtime/project_validator_test.dart`
is the second home. Both invoke one shared body in
`zorphy/test/support/project_validator_test_suite.dart`.

## Mutation scope

`project_validator.dart` leaves `mutation-sweep-backlog.txt` and joins
`mutation-scope.xml` (AGENTS.md rules 6–8), with its measured mutant count in
`mutation-weights.txt`; the backlog budget drops with it.
