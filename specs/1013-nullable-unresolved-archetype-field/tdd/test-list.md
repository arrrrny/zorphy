# TDD Test List — 1013: an unresolved nullable field keeps its source `?`

Feature: a field whose type is an archetype that has not been generated yet keeps
the `?` its source declared, so the first build after the archetype lands does
not silently drop nullability. RED evidence for each cycle lives in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy/test/parser/hierarchy_resolver_test.dart`, group
`an unresolved type keeps the source ? (zorphy#1013)`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A nullable field typed by a not-yet-generated archetype stays nullable | `a nullable field typed by a not-yet-generated archetype stays nullable` | COMPLETE |
| 2 | A computed getter typed by a not-yet-generated archetype keeps its `?` too | `a computed getter typed by a not-yet-generated archetype keeps …` | COMPLETE |
| 3 | The source-text recovery also covers a field-form declaration and its follow-on shapes | `the source-text recovery also covers a field-form declaration and …` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of `hierarchy_resolver.dart`.** The file is graded by
  the merge gate; this PR extends its assertions, not its scope.
