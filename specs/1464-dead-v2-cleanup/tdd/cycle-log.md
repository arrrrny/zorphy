# TDD cycle-log — #1464 remove dead v2 artifacts

## What changed
Delete dead v2 string-concatenation codegen (`lib/src/helpers/patch_class.dart`
`getPatchClass`, `getDistinctFields`, `getEnumPropertyList`) and the analyzer-13
`lib/src/analysis/cross_entity_import_detector.dart`, plus their orphaned test
coverage; clean the mutation manifests + pairing baseline of the deleted paths;
add the lib/src deletion changelog entry (guard #358).

**RED evidence (analyze-based):** with the dead sources deleted but the orphaned test files still present, they do not analyze:
    $ dart analyze test/generation/function_type_patch_test.dart test/analysis/cross_entity_import_detector_test.dart test/runtime/cross_entity_import_detector_evaluated_test.dart
    84 issues found — deletion-caused: Undefined name 'CrossEntityImportDetector' (test/analysis/cross_entity_import_detector_test.dart:20:24, :31:24, :41:26 …), the deleted getPatchClass, and 'lib/src/analysis/cross_entity_import_detector.dart': No such file or directory (remainder pre-existing infos)
      error - test/analysis/cross_entity_import_detector_test.dart:20:24 - Undefined name 'CrossEntityImportDetector'.

## GREEN — orphaned coverage removed, live suite intact
Removed the now-orphaned test files (`function_type_patch_test.dart`,
`cross_entity_import_detector_test.dart`,
`cross_entity_import_detector_evaluated_test.dart`) and the dead-helper groups in
`test/runtime/helpers_evaluated_test.dart` (kept the 4 live-helper groups).
Live suite:

    $ dart test -j 2 test/runtime/helpers_evaluated_test.dart
    00:00 +36: All tests passed!

`dart analyze --fatal-infos` on the changed lib/test files: No issues found.
Mutation inventory: 12/12 pass. Test-pairing gate: OK (baseline clean, shrank-only).

## Note — SharedResources compat-shim removal (criterion #2)
Also removed the empty `SharedResources` busy-wait singleton from
`lib/src/mcp/zorphy_mcp_server.dart`, its `await` in `main`, and its group in
`zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` (behavior-preserving:
the await was a no-op lazy init). The MCP contract suite still passes 6/6 on the
remaining groups; `dart analyze --fatal-infos` clean on the edited files.
