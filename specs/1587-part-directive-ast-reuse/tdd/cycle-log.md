# Issue #1587 — eliminate the redundant `_validatePartDirective` re-read: TDD cycle log

Feature: `_validatePartDirective` reuses the already-parsed `CompilationUnit`
instead of re-reading the input library from disk once the AST is available.

PR: arrrrny/zorphy#1652 (branch `feat/issue-1587`, head `463ea402`).
Every command was run from the
`/var/tmp/fix-pr-arrrrny_zorphy-1652-70cff8d6-c2c1-4d51-83cf-e798606a6162`
clone of `arrrrny/zorphy` on `feat/issue-1587`, in the `zorphy` package
directory, with the base (`origin/master`) version of
`zorphy/lib/src/shared_part_builder/builder_core_build.dart` swapped in for RED.

---

## Cycle 1 — the input library is re-read from disk after AST resolution

Old `_validatePartDirective` (base, `zorphy/lib/src/shared_part_builder/builder_core_build.dart:269-290`)
resolved the part directive with `buildStep.readAsString(buildStep.inputId)`
after the AST had already been obtained — one redundant disk read per build.
The fix hoists the `CompilationUnit` and validates the directive from the AST
(0 reads), keeping the source-read + warning fallback only for resolvers that
cannot expose the AST.

**RED evidence (commands run):**

```
$ cd zorphy && git checkout origin/master -- zorphy/lib/src/shared_part_builder/builder_core_build.dart
$ dart test -j 2 test/shared_part_builder/builder_core_build_test.dart
00:00 +0: loading test/shared_part_builder/builder_core_build_test.dart
00:00 +0: the IR cache serves the identical graph for an unchanged closure and re-resolves when a dependency digest changes
00:56 +1: the IR cache stays bounded and evicts when the bound is lowered
01:12 +2: a cross-library hierarchy builds and emits the colocated part
01:25 +3: #1587: the input library is not re-read via readAsString once the AST is available
01:40 +3 -1: #1587: the input library is not re-read via readAsString once the AST is available [E]
  Expected: <0>
    Actual: <1>
  _validatePartDirective re-read the input via readAsString even though the AST was already resolved (#1587); it must reuse the parsed CompilationUnit instead.

01:51 +4 -1: Some tests failed.

Failing tests:
  test/shared_part_builder/builder_core_build_test.dart: #1587: the input library is not re-read via readAsString once the AST is available

dart test -j 2 test/shared_part_builder/builder_core_build_test.dart → 01:51 +4 -1: Some tests failed.
(RED_EXIT=1)
```

The other four tests pass on the old code — the failure is exactly the
redundant read (#1587), not a masked regression: the IR-cache tests and the
cross-library build are green, and the missing-part throw (#1587 test #2) is
green because the old strict AST check in `_build` already threw before the
redundant re-read.

**GREEN (fixed lib, same test file):**

```
$ cd zorphy && git checkout HEAD -- zorphy/lib/src/shared_part_builder/builder_core_build.dart
$ dart test -j 2 test/shared_part_builder/builder_core_build_test.dart
00:00 +0: loading test/shared_part_builder/builder_core_build_test.dart
00:00 +0: the IR cache serves the identical graph for an unchanged closure and re-resolves when a dependency digest changes
00:25 +1: the IR cache stays bounded and evicts when the bound is lowered
00:34 +2: a cross-library hierarchy builds and emits the colocated part
00:41 +3: #1587: the input library is not re-read via readAsString once the AST is available
00:49 +4: #1587: a missing part directive with the AST available throws and does not re-read the input
00:55 +5: All tests passed!

dart test -j 2 test/shared_part_builder/builder_core_build_test.dart → 00:55 +5: All tests passed!
(GREEN_EXIT=0)
```

The AST path reads the input 0 times; the missing-part case still throws
`InvalidGenerationSourceError` before any write, still with 0 reads.

---

## Remaining coverage (sliced; full suite deferred to the merge gate)

The `tdd_artifact_gate` this PR owes (the review finding) passes with this log
present: `bash scripts/tdd_artifact_gate.sh --base origin/master --head HEAD`.
The wider slice — the finding-named test with its `builder_core_graph_test.dart`
mirror and the `validator/archetype_validator_test.dart` part-directive test,
plus package-wide `dart analyze --fatal-warnings` and `dart format
--set-exit-if-changed` on the touched PR paths — is recorded on the PR's
resolution summary; the full suite stays with the merge gate.