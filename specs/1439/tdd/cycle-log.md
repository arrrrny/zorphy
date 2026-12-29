# TDD cycle log — #1485 review fixes (barrel-aware reverse closure + dead null-check)

Follow-up to the review findings on PR #1485 (`fix/issue-1439`, base `d5918ac`).
Two findings in `zorphy/lib/src/shared_part_builder/builder_core.dart`, plus the
pre-merge TDD artifact the merge gate requires.

## Cycle 1 — RED: a cross-library child reached only through an export-only barrel is omitted

The 🟡 finding: the builder's reverse closure (`_buildEdges`) was import-only
(`importers[target] += importer`) while the forward closure (`_samePackageClosure`)
followed exports too — so a child reachable only via an export-only barrel (the
barrel exports the parent, does not import it; the child imports the barrel) was
omitted from the hierarchy component and the parent was emitted as a finalized
leaf (`final class Parent`, no chaining constructor) — the #1399 failure for that
shape.

New regression test: `zorphy/test/emission/issue_1439_crosslib_single_resolution_test.dart`
→ `a child reachable only through an export-only barrel is seen (barrel gap)`.
Fixture: `lib/parent.dart` (`abstract class $Parent`), `lib/barrel.dart`
(`export 'parent.dart';`), `lib/child.dart` (`import 'barrel.dart';
abstract class $Child extends $Parent`). The test builds the PARENT and asserts
it is NOT emitted as a finalized leaf.

Command (run before the fix, i.e. against the import-only reverse closure):

- `cd zorphy && dart test -j 2 test/emission/issue_1439_crosslib_single_resolution_test.dart --name "barrel gap"`

**RED evidence:**

→ `00:08 +0 -1: Some tests failed.`

```
Expected: not contains 'final class Parent'
  Actual: '// dart format width=80\n'
            'final class Parent implements ZorphyValueBase, ZorphyBoundedWireEncodable {\n'
            'final class ParentLenses {\n'
            'abstract final class ParentFields {\n'
  Reason: the parent must NOT be emitted as a finalized leaf even though the
          only cross-library child reaches it through an export-only barrel —
          the export-aware reverse closure must supply that child so the
          parent is emitted cross-library-aware (#1399)
```

The parent was emitted `final class Parent` — finalized as a leaf — because the
reverse closure never crossed the export edge into the barrel, so the child was
absent from the IR.

## Cycle 1 — GREEN: export-aware reverse closure

Fix in `zorphy/lib/src/shared_part_builder/builder_core.dart`: `_PkgGraph` gains
reverse export edges (`exporters[target] += exporter`), `_buildEdges` records
`fragment.libraryExports` alongside `libraryImports`, and `_hierarchyComponent`
walks both reverse directions (`importers[lib]` ∪ `exporters[lib]`), mirroring the
forward closure's edge set. The barrel test now sees the child and the parent is
not finalized.

Command (after the fix):

- `cd zorphy && dart test -j 2 test/emission/issue_1439_crosslib_single_resolution_test.dart`

**GREEN evidence:**

→ `00:12 +2: All tests passed!` (the original direct-import test + the new barrel test)

## Cycle 2 — GREEN: dead null-check / doc mismatch in `_enumerateLibGraph` (🔵 finding)

The 🔵 finding: `_packageGraph`'s `if (base == null)` was dead — `_enumerateLibGraph`
never returned null (its no-`lib/` branch returns an empty `_PkgGraph`), yet its doc
claimed it returned null. Fix: made `_enumerateLibGraph` non-nullable
(`Future<_PkgGraph>`), removed the dead null check in `_packageGraph`, and corrected
the doc to "Returns an empty graph when the package root has no readable `lib/`."
No behavior change (the check was unreachable). Covered by the mirrored unit test and
`dart analyze` (clean).

Command:

- `cd zorphy && dart analyze lib/src/shared_part_builder/builder_core.dart`
- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_test.dart`

**GREEN evidence:**

→ `No issues found!` (analyze)
→ `00:13 +3: All tests passed!` (mirrored `builder_core_test`: build path + IR cache)

## Slice verification (changed-scope, per the fixes brief)

Full suite is deferred to the merge gate (the merge task is the fleet's only
whole-suite owner). Slices run for this fixes round:

- `dart test -j 2 test/shared_part_builder/ test/emission/issue_1439_prefixed_mock_seed_test.dart test/emission/issue_1439_paths_and_testlib_test.dart test/emission/shared_part_builder_test.dart`
  → `01:22 +22: All tests passed!`
- `dart analyze lib/src/shared_part_builder/builder_core.dart` → `No issues found!`