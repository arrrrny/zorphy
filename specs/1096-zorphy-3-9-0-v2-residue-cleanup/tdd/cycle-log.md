# TDD Cycle Log — Issue #1027 (3.9.0 v2-residue cleanup)

Append-only evidence for the removals carried by `feat/issue-1027`:
`List_E`, `Opt`/`OptExtension`, the legacy `Patch<T>` entry point,
`MergeMode`, the smart-merge module, `ZorphyScalarKeyAccess`, and the
`json_annotation` dependency of `zorphy_annotation`.

The removing change is pinned by one evaluated regression,
`zorphy/test/release/v2_residue_absence_test.dart`: it asserts the sources are
gone, the barrels no longer export them, the two legacy declarations are gone
from their files, and layer 0 depends on `crypto` + `meta` only. It was written
before any deletion, so its failure is the RED record for the whole cleanup.

---

## Cycle 1 — RED: the absence gate fails on the 3.8.5 tree

**Test-first step.** `v2_residue_absence_test.dart` was added to the untouched
tree. Every group failed: all four removed paths still existed, the barrels
still exported the surface, `Patch<T>` / `ZorphyScalarKeyAccess` were still
declared, and `zorphy_annotation` still listed `json_annotation`.

**RED evidence** (command run, output excerpted):

- `cd zorphy && dart test -j 2 test/release/v2_residue_absence_test.dart` →
  `00:00 +0 -4: Some tests failed.`
  - `the removed sources no longer ship` → `Expected: empty` / `Actual: [...]` (non-empty)
  - `the barrels no longer export the removed surface` → a `src/List_E.dart` export was found
  - `the legacy Patch<T> and ZorphyScalarKeyAccess declarations are gone` → the `abstract class Patch<T>` block was found in `patch.dart`
  - `zorphy_annotation depends only on crypto and meta` →
    `Expected: Set:['crypto', 'meta']` / `Actual: Set:['crypto', 'json_annotation', 'meta']`

**GREEN step.** Deleted the three deprecated annotation sources and
`zorphy/lib/src/merge/`, removed the legacy `Patch<T>` and
`ZorphyScalarKeyAccess` declarations, dropped the `implements Patch<…>` clauses
and their `applyTo` legacy entry points (generated patch classes keep emitting
`applyTo` for their own callers), trimmed the barrel exports, and removed
`json_annotation` from `zorphy_annotation/pubspec.yaml`.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release/v2_residue_absence_test.dart`
  → `00:00 +4: All tests passed!`
