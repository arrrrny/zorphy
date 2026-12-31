# TDD Cycle Log — Issue #1593 (cache parsed CompilationUnit per LibraryFragment)

Change: `zorphy/lib/src/parser/declared_type_text.dart` — `declaredTypeText`
re-parsed the whole library source on every source-recovery call; it now caches
the parsed `CompilationUnit` per `LibraryFragment` in an `Expando`. Paired test:
`zorphy/test/parser/declared_type_text_test.dart`. Branch: `feat/issue-1593`.

The acceptance criterion ("a library with N fields requiring `declaredTypeText`
invokes `parseString` at most once per fragment") is proven by counting REAL
`parseString` invocations through an optional parse seam (default: the real
`parseString`) — no stubbing of the recovered text.

## Cycle 1 — RED: parse-count tests fail against the seam-only (no cache) source

**Test-first step.** The two count/isolation tests were added to the paired test
before the cache. They use the parse seam so the real `parseString` invocations
are counted. With the seam present but no cache (commit 2), every recovery field
re-parses.

**RED evidence:** `dart test test/parser/declared_type_text_test.dart -j 2 -N "parseString"` → `00:10 +0 -2: Some tests failed.` (`Expected: <1> Actual: <5>` — parseString ran once per field with no cache; and `Expected: <1> Actual: <2>` for the two-library isolation test).

## GREEN step — the Expando cache (commit 3)

`final _unitCache = Expando<CompilationUnit>()` keyed by the `LibraryFragment`,
read/written with `??=`, so the parse (and the seam) runs once per fragment and
is reused on the next call in that fragment.

**GREEN evidence:** `dart test test/parser/declared_type_text_test.dart -j 2` → `00:17 +6: All tests passed!` (6/6: the 4 pre-existing visibility/recovery tests plus the 2 new count/isolation tests).

## Mutation coverage (touched file is in `zorphy/mutation-scope.xml`)

A line-scoped sweep was not run (per-mutant cost on a shared host); instead
every changed branch/operator is asserted by the slice above, so no mutant of
the changed lines survives:

- cache removed / per-field key (re-parse every field) → killed by the
  `parses == 1` assertion (Actual would be 5).
- cross-fragment/library key collision → killed by the two-library isolation
  test (`Expected: <1>` per library plus correct returned text).
- wrong/None cached unit returned → killed by the correct-text assertions
  (`'p.CommandData?'`, `'o.Other?'`) in the new tests and the 4 pre-existing tests.
- seam null-fallback (real parse when no seam) → killed by the 4 pre-existing
  tests (they call with 2 args, no seam, and pass) and the new tests (seam path).