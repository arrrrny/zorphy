# Cycle Log — 1583: eliminate the lint suppressions in archetype_bases.dart and declared_type_text.dart

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-31. Issue: arrrrny/zorphy#1583.

Criterion 1 (`avoid_dynamic_calls` suppressions in
`zorphy_annotation/lib/src/archetype_bases.dart`) is already satisfied on
master: #1669 (4.0.0) retired the 3.7.0 dynamic fallbacks, so
`git grep -n avoid_dynamic_calls origin/master -- zorphy_annotation/lib`
returns no matches. This log records criterion 2.

---

## Cycle 1 — the stale file-level `experimental_member_use` ignore is removed

**Test-first step.** Added a guard to
`zorphy/test/parser/declared_type_text_test.dart` — the mirrored pair of
`lib/src/parser/declared_type_text.dart` — that the parser source carries no
`// ignore(_for_file): ... experimental_member_use` directive. Run against the
pre-change source (the ignore line still on line 1, as on `origin/master`),
the guard fails.

**RED evidence**

- `cd zorphy && dart test -j 2 --plain-name 'the parser source carries no experimental_member_use suppression' test/parser/declared_type_text_test.dart`
  → `00:00 +0 -1: Some tests failed.` —
  `declared_type_text.dart must not suppress experimental_member_use (issue #1583)`

**GREEN step.** Removed the stale `// ignore_for_file: experimental_member_use`
header (and the blank line it left) from
`zorphy/lib/src/parser/declared_type_text.dart`. The analyzer APIs the parser
uses are stable in the locked analyzer (14.8.0), so the suppression hid
nothing.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/parser/declared_type_text_test.dart`
  → `00:07 +7: All tests passed!`
- `cd zorphy && dart analyze --fatal-warnings`
  → `No issues found!`
- `cd zorphy && dart format --output=none --set-exit-if-changed lib/src/parser/declared_type_text.dart test/parser/declared_type_text_test.dart`
  → `Formatted 2 files (0 changed)`
