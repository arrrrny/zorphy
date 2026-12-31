# TDD Test List — 1593: parse the CompilationUnit once per LibraryFragment

Feature: `declaredTypeText` re-parsed the whole library source on every
source-recovery call; it now caches the parsed `CompilationUnit` per
`LibraryFragment` in an `Expando`, so `parseString` runs once per fragment
across all of a fragment's recovery fields. RED evidence for each cycle lives
in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy/test/parser/declared_type_text_test.dart` (the paired
test for `zorphy/lib/src/parser/declared_type_text.dart`), with the runtime
recovery shapes (field/getter/parameter, nested invalid arguments, mixins,
extensions, enums) asserted in `test/runtime/declared_type_text_evaluated_test.dart`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A type imported only under a prefix keeps that prefix (`p.CommandData?`, `List<p.CommandData>`) | `a prefix-only type keeps its written spelling` | COMPLETE |
| 2 | An unprefixed type keeps the analyzer display string | `an unprefixed type keeps the analyzer display string` | COMPLETE |
| 3 | A hidden name recovers the prefix spelling from source | `a hidden name recovers the prefix spelling from source` | COMPLETE |
| 4 | A Record or Function field containing a prefixed type recovers the source spelling (the #1440 regression) | `a Record or Function field containing a prefixed type recovers the source spelling` | COMPLETE |
| 5 | `parseString` runs at most once per fragment across N recovery fields (the #1593 cache) | `parseString runs at most once per fragment across N recovery fields` | COMPLETE |
| 6 | No cross-library cache hit: a second fragment parses once for itself | `parseString runs once per library fragment (no cross-library cache hit)` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A line-scoped mutation sweep of `declared_type_text.dart`.** The file is
  graded by the merge gate; the cycle-log records why the slice above is
  sufficient instead (no mutant of the changed lines survives the parse-count
  and isolation assertions).