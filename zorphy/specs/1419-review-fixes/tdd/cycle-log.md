# Cycle Log — 1419 fixes round: CodeRabbit findings on PR #1419 (`fix/issue-1418`)

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-28. Pool task 083876c8-bd66-44c6-9c19-cb6a18973d50
(Apply Review Fixes 1419). Branch `fix/issue-1418`, head at mint
`d90743266506707c28d0bc2b6ebdcfa47e761d5f`.

---

## The round

CodeRabbit's six inline findings on PR #1419 (the zuraffa review itself was
clean — "No actionable issues"). Each is one behavior below; the regression
tests live in the mirrored pairs `zorphy/test/runtime/entity_creator_test.dart`
(findings 3, 4b) and `zorphy/test/cli/generators/entity_template_generator_test.dart`
(findings 2, 5).

1. `entity_creator.dart` — regenerate the public API snapshot (`api.txt`).
2. `entity_creator.dart` — a workspace member reads only the lock beside its
   root; the workspace root lock is invisible, so `coreVersion` was `null`.
3. `entity_creator.dart` — a relative output dir from a package subdirectory
   walks to `.` and stops, missing the package root above the cwd.
4. `creation_helpers.dart` — the TDD artifact gate wants this cycle-log; and
   the gate read `baseOutputDir`'s lock instead of the effective output
   package's.
5. `entity_template_generator.dart` — a double-quoted umbrella import was not
   recognised by `_importUriOf`, so the umbrella was emitted twice.

## RED (before the fixes)

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/runtime/entity_creator_test.dart test/cli/generators/entity_template_generator_test.dart --name "relative output dir|effective output package lock|workspace root lock|double-quoted umbrella"`
  → `00:01 +0 -4: Some tests failed.`
  - workspace member (finding 2): `Expected: '8.0.0-dev.68' Actual: <null>` —
    the member lock lookup returned null, the workspace root lock unseen.
  - relative output from a package subdirectory (finding 3): the generated
    scaffold kept `import 'package:zorphy_annotation/zorphy_annotation.dart';`
    — the root lock above the cwd was never found (`coreVersion == null`).
  - effective output package (finding 4b): same — the base package's dev.67
    lock won over the dev.68 output package.
  - double-quoted umbrella (finding 5): `Expected: <1> Actual: <2>` — the
    umbrella was emitted twice (the double-quoted consumer import survived
    the dedupe filter).

## GREEN (after the fixes)

Fixes, smallest change set that keeps every other behavior identical:

1. `entity_template_generator.dart` — `lockedZuraffaCoreVersion` falls back
   to the nearest ancestor workspace root lock (a pubspec.yaml declaring
   `workspace:`) when the member has no lock; a member lock that names
   `zuraffa_core` still wins; no applicable lock still answers `null`.
   `_importUriOf` recognises double-quoted URIs (full directives and bare)
   so the dedupe matches regardless of quote style; prefixed/conditional
   directives stay preserved verbatim.
2. `entity_creator.dart` — `_packageRootOf` absolutizes before walking (so a
   relative output from a package subdirectory finds the root above the cwd);
   `_lockedCoreVersionOf` resolves the effective output dir and `_createImpl`
   passes it to both host and subtype generation (finding 4b), while the
   public `coreVersion` getter keeps its `baseOutputDir` contract.
3. `zorphy/api.txt` regenerated via `zorphy/tool/api_summary_regenerate.sh
   --write` — adds the `coreVersion` getter and the `generateSubtypeFiles`
   `coreVersion` parameter (finding 1).

- `cd zorphy && dart test -j 2 test/runtime/entity_creator_test.dart test/cli/generators/entity_template_generator_test.dart test/runtime/entity_creator_core_version_test.dart`
  → `00:03 +124: All tests passed!` — the 4 new regression tests plus the
  PR's 7 #1418 gate tests and the existing suites in those mirrors.
- `dart analyze` on the five changed files: `No issues found!`
- `dart format --set-exit-if-changed` on the five changed files: clean.

Sliced scope: the findings-named tests and the `test/**` mirrors of the three
changed lib sources. The full suite is deferred to the merge gate.