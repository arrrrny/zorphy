# TDD Test List — 1239: the lens setter casts a covariant-narrowed field to the leaf type

Feature: the JSON-pointer lens setter casts each dispatch arm's value to the
receiver's declared field type (the concrete leaf's declaration, read
nearest-first), not to the root's declaration, so a covariant-narrowed
nullable field type-checks instead of emitting an `argument_type_not_assignable`
cast. Backfilled from `tdd/cycle-log.md` cycle 1: this spec landed with a cycle
log only, and the repo's backfill-completeness gate requires a test list beside
it (issue #392, scope B).

## Behaviors → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | The setter cast targets the leaf declaration (`value as Dog?`), never the root's (`value as Animal?`) | `zorphy/test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart` (`the setter cast targets the leaf declaration, not the root`) | DONE |
| 2 | The emitted part analyzes clean under `--fatal-infos` (no `argument_type_not_assignable`) | `zorphy/test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart` (`the emitted part analyzes clean under --fatal-infos`) | DONE |
| 3 | A covariant-narrowed field casts each dispatch arm to the leaf declaration — the paired unit assertion | `zorphy/test/emission/json_pointer_emitter_test.dart` (`a covariant-narrowed field casts each arm to the leaf declaration`) | DONE |

## Not in this list (named, not silently dropped)

- The `then`-lens nested-target cast and the skip-cast-when-types-agree rule
  are recorded in the cycle log's GREEN step, but the log names no test that
  asserts them alone; they are exercised through rows 1–3.
