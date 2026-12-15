# Test list — 1113

| # | Behavior | Test | State |
|---|----------|------|-------|
| 1 | `zorphy_annotation` analyzes clean under the strict options | `zorphy_annotation/analysis_options.yaml` + `dart analyze` | DONE |
| 2 | `zorphy_migrator` analyzes clean under the strict options | `zorphy_migrator/analysis_options.yaml` + `dart analyze` | DONE |
| 3 | The annotation `api.txt` golden matches the tree | `zorphy_annotation/test/api_summary_golden_test.dart` | DONE |
| 4 | The migrator `api.txt` golden matches the tree | `zorphy_migrator/test/api_summary_golden_test.dart` | DONE |
| 5 | The zorphy `api.txt` golden matches the tree with no non-public type opt-out | `zorphy/test/api/api_summary_golden_test.dart` | DONE |
| 6 | The exported surface names no `lib/src/` type | `zorphy/api.txt` (no `(non-public)`) | DONE |
| 7 | The `WireKind` matrix test still imports its vocabulary from `src/` | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |
| 8 | The version-checker seam is reachable from tests without being exported | `zorphy/test/cli/services/version_checker_test.dart` | DONE |
| 9 | Plugin contexts are built from the IR in tests without a public factory | `zorphy/test/plugin/v3_plugin_pipeline_test.dart`, `zorphy/test/runtime/plugin_context_evaluated_test.dart` | DONE |
| 10 | A rich generated part analyzes clean without `UNNECESSARY_CAST` suppression | generated `_golden_matrix_fixtures.zorphy.dart` in a strict probe package | DONE |
| 11 | A composed `$`-bearing part analyzes clean under `--fatal-infos` (no warning tolerance) | `zorphy/test/emission/dollar_field_name_escape_test.dart` | DONE |
| 12 | A legacy part whose member exists but is not callable names the stale part | `zorphy_annotation/test/archetype_bases_test.dart` | DONE |
