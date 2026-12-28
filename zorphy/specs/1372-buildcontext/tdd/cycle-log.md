# Cycle Log — 1372 build-context resolution (cwd walk-up to the on-disk package root)

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-28. Pool task fdcc69b3-b4b9-4362-a9f6-b8f0a26b2948
(bug-mode implement for arrrrny/zorphy#1372). Branch `fix/issue-1372-buildcontext`.

Completes the build-context gap left by the prior fix on master
(9968c86e "#1379 follow-up to #1376", which read the consumer
`analysis_options.yaml` only when the build-step PackageConfig root was a
`file:` URI). build_runner maps EVERY package root to an `asset:` URI
(`_transformToAssetUris`), so in a real build the in-memory root has no
filesystem path and the consumer's `formatter: trailing_commas: preserve`
went unread → defaulted to `automate` → the emitted registry was the
attached-multiline form the consumer's own gate rewrites to the expanded form
(red). This change recovers the file root by walking up from the build working
directory to the nearest `.dart_tool/package_config.json` (which carries the
`file:` roots) and resolving the consumer library through it.

## The behavior added

`shared_part_builder_emission.dart`:
- `_filesystemRootFromCwd(String packageName)` — walks up from `Directory.current`
  (max 32) to the nearest `.dart_tool/package_config.json`, finds the package,
  resolves its `rootUri` (relative to `<dir>/.dart_tool/` or absolute), verifies
  `<root>/lib` exists, returns the root or null (skips `asset:` roots by the
  `lib/` existence check; keeps walking up).
- `_resolveConsumerLibraryPath` — adds `<fsRoot>/<rest>` and `<fsRoot>/lib/<rest>`
  candidates after the existing ones, before the `File.exists` loop.

## RED (before the fix)

**RED evidence (commands run, outputs excerpted):**

Temporarily disabling the walk-up (injecting an early `return null;` in
`_filesystemRootFromCwd`) and running the new build-context regression test:

- `cd zorphy && dart test test/emission/issue_1372_workspace_build_context_test.dart -j 1`
  → `00:00 +1 -1: Some tests failed.`
  - "resolves preserve through the cwd walk-up to the on-disk file root":
    `Expected: TrailingCommas:<TrailingCommas.preserve> Actual: TrailingCommas:<TrailingCommas.automate>`
    — with the `asset:` in-memory root and no walk-up, there is no filesystem
    path to read the consumer's `analysis_options.yaml`, so it defaulted to
    `automate` (the #1372 red).
  - "a package absent from the on-disk config still defaults to automate"
    still passed (`+1`) — the negative guard is intact.

This is the build-context shape the real zuraffa_ui workspace build produces
(`pkgConfigRoot=asset:zuraffa_ast/`), which previously regenerated the
collapsed form and failed `dart format --set-exit-if-changed`.

## GREEN (after the fix)

Fix, smallest change set that keeps every other behavior identical (the
existing `file:`-root and `package:`-URI resolution paths are untouched; the
walk-up only adds a fallback when the in-memory root is not a filesystem path):

- `cd zorphy && dart test test/emission/issue_1372_workspace_build_context_test.dart -j 1`
  → `00:00 +2: All tests passed!` (preserve via walk-up; unknown package → automate).
- Full emission suite:
  `dart test test/emission/issue_1372_trailing_commas_test.dart test/emission/issue_1372_workspace_build_context_test.dart test/emission/issue_1379_asset_path_resolution_test.dart test/shared_part_builder_emission_test.dart -j 2`
  → `00:18 +20: All tests passed!`
- `dart analyze` on the changed lib source + new test: `No issues found!`
- Real consumer regeneration (the build context this guards):
  - standalone zuraffa_ast (path override to the fixed zorphy): build exit 0,
    `ui_node.zorphy.dart` 26 expanded / 0 collapsed, `dart format
    --set-exit-if-changed lib` exit 0.
  - zuraffa_ui workspace `packages/zuraffa_ast` (asset: packageConfig root,
    build cwd = package dir, on-disk root `.dart_tool/package_config.json`
    with the file root): build exit 0, 26 expanded / 0 collapsed, format gate
    exit 0.
- `dart run api_summary --check` (zorphy): exit 0 — no public API change
  (the fix is internal).

Sliced scope: the walk-up lib source, its paired build-context regression test,
and this cycle log. The full zorphy suite is deferred to the merge gate.

---

## Review-hardening round — pool task a34cb2f4-32bd-4edb-80df-9de9efe44efe (Apply review fixes #1424)

Follow-up round resolving the five inline review findings on this branch
(coderabbitai minor nits + the zuraffa-review[bot] format nit), on top of the
#1372 fix above. All applied; none skipped as stale.

| Finding | Fix | Evidence |
|---|---|---|
| formatter nit on `issue_1372_workspace_build_context_test.dart` (lines 74–124, no trailing newline) | `dart format` the file | `dart format --set-exit-if-changed` exit 0 (all 3 changed files clean) |
| `_filesystemRootFromCwd`: `Directory.current` throws when the build cwd is removed, escaping `_resolveConsumerLibraryPath` | wrap the getter in try/catch → `return null` | `dart analyze` clean; emission slice green |
| fs-root candidate order: `<root>/<rest>` preferred over `<root>/lib/<rest>` for a non-lib/ rest | reorder: prefer the lib-relative candidate, keep the root-level one second as fallback | NEW test in `test/shared_part_builder_emission_test.dart` ('fs-root candidate order prefers lib/') — proven to FAIL on the pre-fix order (`Expected: preserve, Actual: automate`) and pass with the fix |
| root/alt `lib/` existence checks used the percent-encoded `Uri.path` (spaces in cwd/root → false null → automate) | validate `scheme == 'file'` and check `toFilePath()` before appending `/lib` | `dart analyze` clean; emission slice green |
| test set the process-wide `Directory.current` (races concurrent suites under `-j 2`) | zone-local `IOOverrides.runZoned(getCurrentDirectory: …)` around the resolver call; no process cwd change | regression slice 8/8 (incl. both walk-up tests) |

Sliced scope: the emission 1372/1379 neighbor slice (8/8) and the paired test
with the new ordering case (13/13), `dart analyze` on the changed files
(no issues), format check, `scripts/check_test_pairing.sh` (OK), 
`scripts/tdd_artifact_gate.sh` (pass), `dart run api_summary --check` (exit 0
— no public API change). The full zorphy suite is deferred to the merge gate.