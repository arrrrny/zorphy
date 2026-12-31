# TDD cycle log — #1567 sort lib/ enumeration + Windows POSIX path conversion

## Summary

Fixes arrrrny/zorphy#1567 in
`zorphy/lib/src/shared_part_builder/builder_core_support.dart`:

1. `_enumerateLibGraph` sorts the `libDir.listSync(recursive: true)` entries by their
   POSIX-relative path, so the package graph enumerates deterministically (was
   filesystem/inode order).
2. The relative path is converted with the path's own separator style and re-emitted as
   POSIX, so Windows `\` paths produce correct `package:` URIs (was `p.posix.relative`,
   which read `\` as a literal character).

## Cycle 1 — RED: deterministic enumeration order

Test (paired, `zorphy/test/shared_part_builder/builder_core_support_test.dart`) builds a
fixture package with 8 `lib/*.dart` files created in reverse-sorted order through the REAL
builder and asserts the cached graph's libraries are path-sorted.

Command (unfixed tree, before any lib change):

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_support_test.dart --plain-name "deterministic path order"`

**RED evidence:**

→ `00:09 +0 -1: Some tests failed.`

Excerpt:

```text
the package graph enumerates lib/ in deterministic path order (#1567) [E]
  Actual: [alpha.dart, xray.dart, bravo.dart, mike.dart, yankee.dart, delta.dart, zeta.dart, charlie.dart]
  Which: at location [1] is 'xray.dart' instead of 'bravo.dart'
  lib/ enumeration must be path-sorted/deterministic (issue #1567); got: [alpha.dart, xray.dart, bravo.dart, mike.dart, yankee.dart, delta.dart, zeta.dart, charlie.dart]
```

The order is filesystem/inode-defined, not path-sorted — the reported defect.

## Cycle 2 — GREEN: fix lands (sort + POSIX conversion)

`builder_core_support.dart`: `_enumerateLibGraph` sorts the entries by POSIX-relative path
and converts each relative path via the new `_posixRelative` helper (windows-style when the
paths carry `\`, else the OS default, then POSIX-normalised). `SharedPartCacheDebug.posixRelative`
exposes the helper for tests. Added the Windows-conversion test.

Command:

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_support_test.dart`

**GREEN evidence:**

→ `00:16 +4: All tests passed!`

Blast-radius slice green: `test/shared_part_builder/` (19) and
`test/emission/{shared_part_builder_test,shared_part_builder_format_test,issue_1439_paths_and_testlib_test}.dart` (16).
`dart analyze --fatal-warnings` clean on the three touched files (package-wide shows only
pre-existing issues in untouched files, none from this change). `dart format` clean.

## Line-scoped mutation check (builder_core_support.dart is in mutation-scope.xml)

Mutated the two changed lines in turn and confirmed the paired test detects each (mutant killed):

- (A) removed the path sort → ordering test FAILED (filesystem order) — sort mutant killed.
- (B) reverted `_posixRelative` to the old `p.posix.relative` → Windows test FAILED
  (`Actual: ../C:\pkg\lib\a.dart` backslashes instead of `a.dart`) — conversion mutant killed.

Both mutations restored; the file is green again.

## Assessment note

No pre-existing `.specify/bugs/` assessment existed for #1567; `/skill:speckit-bug-assess`
was run and its verdict (valid, medium) matches the issue body's root cause and prescribed
implementation (see `.specify/bugs/builder-core-list-sync/assessment.md` in the working clone).

## Linux-host note (honest limitation)

The Windows `\`-separator branch is not reproducible through the real filesystem on Linux
(a POSIX `readdir` never yields `\` separators, and on Linux the literal fix is POSIX-
equivalent to the old code). The Windows conversion is therefore covered by a unit test of
the real `_posixRelative` helper with Windows-style path strings (via the repo's existing
`SharedPartCacheDebug` test-facade pattern), not by an end-to-end Linux repro. The ordering
criterion is red-first end-to-end through the real builder. A true end-to-end Windows red
requires a Windows host; the helper is correct and matches the prescribed expression on
Windows (it selects windows-style for `\` paths, which is what the prescribed `p.relative`
does on Windows).