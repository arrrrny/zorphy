# TDD Test List — 1583: eliminate the lint suppressions in archetype_bases.dart and declared_type_text.dart

Feature: remove the remaining lint suppressions in production `lib/` (issue
#1583). Criterion 2 — the stale file-level `experimental_member_use` ignore in
`zorphy/lib/src/parser/declared_type_text.dart` — is implemented in this PR
with a paired guard test. Criterion 1 — the two `avoid_dynamic_calls`
suppressions in `zorphy_annotation/lib/src/archetype_bases.dart` — is already
satisfied on master: #1669 (4.0.0) retired the 3.7.0 dynamic fallbacks, so
`git grep -n avoid_dynamic_calls origin/master -- zorphy_annotation/lib`
returns no matches.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
| --- | --- | --- | --- |
| 1 | `declared_type_text.dart` carries no `experimental_member_use` suppression | `zorphy/test/parser/declared_type_text_test.dart` | green |
| 2 | `archetype_bases.dart` carries no `avoid_dynamic_calls` suppression (retired by #1669) | `zorphy_annotation/test/archetype_bases_test.dart` | green |

## Not covered by a test, and why

`declared_type_text.dart` only loses a dead lint-suppression comment; the
recovery behavior it implements is asserted by the existing tests in the paired
file above and `zorphy/test/runtime/declared_type_text_evaluated_test.dart`.
