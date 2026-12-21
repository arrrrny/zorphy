# TDD Test List — 1239: the lens setter casts a covariant-narrowed field to the leaf type

Backfilled from `tdd/cycle-log.md` (issue #1243). Every row below is a behavior
the cycle log records RED-then-GREEN; the failing command and output live in the
cycle log.

Feature: a lens setter's dispatch arm rebuilds its receiver
(`_node.copyWith(...)`). `_rebuild` takes the static type of the lens `value`
(`Object?` for the `ZorphyLens<Root, Object?>` switch, the nested target for a
`then` lens) and casts inside each write: `_writeCast(expr, target, valueType)`
casts to the RECEIVER's declared field type (the concrete leaf's declaration,
read nearest-first from `_visibleFields`) and skips the cast when the types
already agree (a cast that cannot narrow is `unnecessary_cast`). The root's
declaration is no longer the cast target for a dispatch arm.

- Source: `zorphy/lib/src/emission/json_pointer_emitter.dart`
- Tests: `zorphy/test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart`,
  `zorphy/test/emission/json_pointer_emitter_test.dart`

## Cycle 1 → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | The setter cast targets the leaf declaration, not the root (`value as Dog?`, not `value as Animal?`) | `issue_1239_lens_setter_covariant_nullable_cast_test.dart` › `the setter cast targets the leaf declaration, not the root` | DONE |
| 2 | A covariant-narrowed field casts each dispatch arm to the leaf declaration (paired unit assertion) | `json_pointer_emitter_test.dart` › `a covariant-narrowed field casts each arm to the leaf declaration` | DONE |
| 3 | The emitted part analyzes clean under `--fatal-infos` (the issue's `argument_type_not_assignable` is gone) | `issue_1239_lens_setter_covariant_nullable_cast_test.dart` › `the emitted part analyzes clean under --fatal-infos` | DONE |

## Verification commands

- `cd zorphy && dart test -j 2 test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart test/emission/json_pointer_emitter_test.dart`
  → `00:23 +4: All tests passed!`
- Touched slice (every test naming `resolvePath` / `JsonPointerEmitter`, plus
  contract tests) → `02:16 +171: All tests passed!`
- `dart analyze --fatal-infos lib/src/emission/json_pointer_emitter.dart test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart test/emission/json_pointer_emitter_test.dart`
  → `No issues found!`
