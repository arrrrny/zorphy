# TDD Test List — 1014: warn when a class subtypes a generated archetype

Feature: `zorphy migrate` names a class that subtypes a generated archetype the
migration would rewrite, instead of leaving the author to discover it after the
codemod has moved the supertype's shape. RED evidence for each cycle lives in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy/test/runtime/migrate_v3_runner_test.dart` unless noted.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A subtype declared in another file than the archetype warns | `cross-file subtype of a generated archetype warns` | COMPLETE |
| 2 | An annotated subtype is not warned — the author already owns that declaration | `an annotated subtype is not warned` | COMPLETE |
| 3 | `apply` warns as well as the dry run; the warning is not a dry-run artifact | `apply warns as well` | COMPLETE |
| 4 | A same-named class with no relationship to the archetype does not warn | `an unrelated same-named class does not warn` | COMPLETE |
| 5 | A same-library subtype of a sealed root does not warn | `a same-library subtype of a sealed root does not warn` | COMPLETE |
| 6 | The committed public-API golden reflects the warning seam | `zorphy/test/api/api_summary_golden_test.dart` (regenerated in this PR) | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of `migrate_v3_runner.dart` / `v3_codemod.dart`.** Both
  are graded by the merge gate; this PR adds assertions, it does not widen
  scope.
