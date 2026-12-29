# TDD Cycle Log — Issue #1438 (per-analysis-session `_packageGraphCache`)

Append-only evidence for the `zorphy/lib/src/shared_part_builder/builder_core.dart`
change carried by `fix/issue-1438` (PR #1481). The defect: the package-graph
cache was keyed on `inputLibrary.session.toString()`, a constant
(`"Instance of 'AnalysisSessionImpl'"` — the analyzer's `AnalysisSessionImpl`
does not override `toString()`), so it never invalidated across analysis
sessions, grew unbounded, and `SharedPartCacheDebug.reset()` did not clear it.
The fix keys the cache on the session object via an `Expando<Map<String,
_PkgGraph>>` (per package root), and `reset()` replaces the `Expando`.

---

## Cycle 1 — RED: a new AnalysisSession receives a stale _PkgGraph

**Test-first step.** The regression test was added before the cache was keyed
per session: it builds in one session (no `extra.dart`), adds a cross-library
subtype file (`lib/extra.dart`), builds in a NEW session, and asserts the new
session's graph contains `extra.dart` while the old session's does not.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_test.dart --plain-name 'never receives a stale _PkgGraph (#1438)'` — against the pre-fix constant-keyed `Map<String, _PkgGraph>` cache (the cache reverted to its old string key, seam adapted to read it):
  → 00:09 +0 -1: a new AnalysisSession never receives a stale _PkgGraph (#1438) [E] → Some tests failed.
  - `a new AnalysisSession never receives a stale _PkgGraph (#1438)` — `Expected: true` / `Actual: <false>` — `new session S2 received a stale _PkgGraph (missing extra.dart)` (`builder_core_test.dart:243:5`).

**GREEN step.** `_packageGraphCache` is now an `Expando<Map<String, _PkgGraph>>` keyed on `inputLibrary.session` (with the per-package-root map inside), and `SharedPartCacheDebug.reset()` replaces the `Expando` (dropping every session's retained graph). `_packageGraph` reads/writes `perRoot[rootPath]` under the session key.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_test.dart --plain-name 'never receives a stale _PkgGraph (#1438)'` → `00:09 +1: All tests passed!`