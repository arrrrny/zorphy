# TDD Test List — 1196: harden the query predicate wire decoder

Feature: `ZorphyFilter.fromWire` rejects malformed wire input with
`FormatException` (never a raw `TypeError`), bounds its recursion, and speaks
`Map<String, Object?>` / `ZorphyFilter<Object?>` in its public API.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A non-string `op` is a `FormatException`, never a `TypeError` | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 2 | A non-string `field` is a `FormatException`, never a `TypeError` | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 3 | A non-map `and`/`or`/`not` child entry is a `FormatException` | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 4 | A nested map with a non-`String` key is a `FormatException` | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 5 | A chain at `maxDepth` decodes and at `maxDepth + 1` is rejected | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 6 | A cyclic `not`/`and` wire is a `FormatException`, not a stack overflow | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 7 | The default bound is `zorphyWireMaxDepth` | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 8 | A `nested` filter counts one depth level | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 9 | Every operator and the sort round-trip through the `Object?` wire API | `zorphy_annotation/test/zorphy_query_predicates_test.dart` | DONE |
| 10 | `api.txt` matches the `Object?` signatures | `zorphy_annotation/test/api_summary_golden_test.dart` | DONE |
