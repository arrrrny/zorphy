# Cycle Log — 1582 deduplicate package_config.json walk-up + ImportResolver field-import loop

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-30. Pool task 0ade6120-5017-457b-a416-463fe880f633
(chore implement for arrrrny/zorphy#1582). Branch `feat/issue-1582`.

## What changed

1. `findPackageConfigRoot` (new, in `zorphy/lib/src/shared_part_builder/builder_core_support.dart`,
   a part of `shared_part_builder.dart`): the single authoritative
   `.dart_tool/package_config.json` walk-up — walk up from `Directory.current`
   to the nearest config, resolve a package's `rootUri` (relative to
   `<dir>/.dart_tool/` or absolute), verify `<root>/lib` exists, return the
   normalized path or null; malformed configs skipped, missing cwd → null.
2. `builder_core_graph.dart` `_packageRoot` walk-up fallback and
   `shared_part_builder_emission.dart` `_filesystemRootFromCwd` now delegate to
   `findPackageConfigRoot` (one helper shared by the builder modules; the
   emitter wraps the path in `Uri.file`). The graph's `buildStep.packageConfig`
   fast path is untouched (it uses the in-memory build config, a different
   source than the on-disk walk-up).
3. `import_resolver.dart`: the duplicated 47-line field-import loop (+ enums
   barrel) is factored into one private `_resolveFieldImports` helper used by
   both `resolveImports` and `resolveSubtypeImports`. Non-field imports
   (`extendsInterface`/`explicitSubtypes` in `resolveImports`, and the trailing
   `dart:typed_data` import) stay in place; insertion order is preserved
   exactly (field imports, enums, extras, Uint8List). Net ≈ −40 LOC in the
   loop, matching the issue's claim.

Note: the issue's finding cited `builder_core_support.dart:54-108` for the
walk-up, but at the finding SHA that code has since moved into
`builder_core_graph.dart` (`_packageRoot`); the current live duplication is
graph `_packageRoot` vs emission `_filesystemRootFromCwd`. Both are now one
helper. The helper is named `findPackageConfigRoot` (not the issue's suggested
`findPackageConfig`) because `package:package_config` exports a same-named
`findPackageConfig` and the library imports that package — the rename avoids
an invasive `hide` on the library import; the acceptance criteria (one
authoritative helper in `shared_part_builder/`, loop collapsed) are met either
way.

## **RED evidence** — before the implementation (helper did not exist)

The new `findPackageConfigRoot` tests did not exist as a working symbol: the
helper was not yet defined, so the test file did not load.

Command (run before editing any `lib/`):

```
cd zorphy && dart test test/shared_part_builder/builder_core_support_test.dart
```

Output (excerpt — real, from the run):

```
00:00 +0: loading test/shared_part_builder/builder_core_support_test.dart
00:00 +0 -1: loading test/shared_part_builder/builder_core_support_test.dart [E]
  Failed to load "test/shared_part_builder/builder_core_support_test.dart":
  test/shared_part_builder/builder_core_support_test.dart:134:18: Error: Method not found: 'findPackageConfigRoot'.
            expect(findPackageConfigRoot('my_pkg'), '${root.path}/my_pkg');
                                           ^^^^^^^^^^^^^^^^^^^
  ... (one such Error per test, 6 total)
00:00 +0 -1: Some tests failed.
→ 00:00 +0 -1: Some tests failed. — red: findPackageConfigRoot did not exist.
```

This is the exact target defect: the deduplicated walk-up helper did not exist,
so the new tests could not pass. (An earlier attempt using the issue's literal
name `findPackageConfig` failed to compile for an unrelated reason —
`package:package_config` exports a same-named `findPackageConfig` and the test
imports that package directly — hence the rename; that is not the evidence for
this fix.)

## GREEN (after the implementation)

Red test committed separately first (`test: add failing regression test for
#1582`, 6648b7a9); implementation in the green commit (58286fe2).

```
cd zorphy && dart test test/shared_part_builder/builder_core_support_test.dart
→ 00:12 +8: All tests passed!          (6 new findPackageConfigRoot + 2 existing)

cd zorphy && dart test test/cli/services/import_resolver_test.dart
→ 00:12 +14: All tests passed!         (13 existing + 1 new dedup-parity)

cd zorphy && dart test test/shared_part_builder/builder_core_graph_test.dart
→ All tests passed!                    (3/3 — the walk-up caller)

cd zorphy && dart test \
  test/emission/issue_1372_trailing_commas_test.dart \
  test/emission/issue_1372_workspace_build_context_test.dart \
  test/emission/issue_1379_asset_path_resolution_test.dart
→ 00:19 +8: All tests passed!          (8/8 — includes #1372 "resolves preserve
                                        through the cwd walk-up to the on-disk
                                        file root", exercising the unified walk-up)

cd zorphy && dart analyze --fatal-warnings \
  lib/src/shared_part_builder/builder_core_support.dart \
  lib/src/shared_part_builder/builder_core_graph.dart \
  lib/src/shared_part_builder_emission.dart \
  lib/src/cli/services/import_resolver.dart \
  test/shared_part_builder/builder_core_support_test.dart \
  test/cli/services/import_resolver_test.dart
→ No issues found!
```

The import_resolver refactor is behavior-preserving: all 13 pre-existing tests
pass unchanged, plus a new parity assertion that `resolveImports` and
`resolveSubtypeImports` return identical imports on a mixed field set (sibling,
umbrella, forward-ref, unresolved→enums, Uint8List tail) — the dedup invariant.

Note on package-wide analyze: it is red on master too, from pre-existing,
build-state issues in files this change does not touch — `example/**` and
`test/audit/_golden_matrix_*.dart` reference generated `.zorphy.dart` parts that
are not built in a slice (they need a build step), plus audit-probe undefined
types. None of those errors are in the four changed lib files or the changed
test files (those analyze clean). Not fixed here (out of scope / build state).