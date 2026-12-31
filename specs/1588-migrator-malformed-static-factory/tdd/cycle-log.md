# TDD Cycle Log — Issue #1588 (malformed migrator static factories)

Issue: arrrrny/zorphy#1588. `ZorphyRenderer._parseStaticFactory` parsed a wrapped factory with `parseString(..., throwIfDiagnostics: false)`, then unconditionally took `holder.body.childEntities.whereType<MethodDeclaration>().first`. An empty or malformed static factory could reach `.first` with no method and abort the migration with `Bad state: No element`.

## Cycle 1 — malformed factories skip cleanly while valid factories survive

**RED evidence.** The failing test was committed before the guard:

- Pre-fix commit: `a059d074 test: add failing regression test for #1588 (malformed static factory skips without StateError)`
- `cd zorphy_migrator && dart test -j 2 test/mapping_test.dart -n "malformed static factory"` → `00:00 +0 -1: Some tests failed.`
- Failure: `Bad state: No element` from `Iterable.first`, with `_parseStaticFactory` at `mapping.dart:374`, reached through `ZorphyRenderer.render`.

**GREEN step.** `_parseStaticFactory` now guards both the holder declaration and parsed method list, returns `null` for malformed or empty factories, and records a structured warning on `ZorphyRenderer.warnings`. Rendering omits skipped factories, `MigratorCli` reports the warning count and snippets, and valid factories remain emitted.

**GREEN evidence.**

- `cd zorphy_migrator && dart test -j 2 test/mapping_test.dart` → `00:00 +31: All tests passed!` (includes both #1588 malformed/empty factory tests).
- `cd zorphy_migrator && dart test -j 2 test/api_summary_golden_test.dart` → `00:25 +2: All tests passed!`.
- `cd zorphy_migrator && bash tool/api_summary_regenerate.sh --check` → exit 0; `ZorphyRenderer.warnings` is present in `api.txt`.
