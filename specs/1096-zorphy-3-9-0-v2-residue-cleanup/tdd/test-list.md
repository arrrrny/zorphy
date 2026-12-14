# TDD Test List — 1096: zorphy 3.9.0 v2-residue cleanup (#1027)

Feature: remove the deprecated v2 surface and tighten `zorphy_annotation`
layer 0 to `crypto` + `meta`, publishing the version-locked trio at `3.9.0`.

| # | Behavior | Test | State |
|---|----------|------|-------|
| 1 | The removed sources (`List_E.dart`, `opt.dart`, `merge_mode.dart`, `zorphy/lib/src/merge/`) do not ship | `zorphy/test/release/v2_residue_absence_test.dart` | DONE |
| 2 | The barrels export none of the removed surface and no `json_annotation` | `zorphy/test/release/v2_residue_absence_test.dart` | DONE |
| 3 | The legacy `Patch<T>` and `ZorphyScalarKeyAccess` declarations are gone | `zorphy/test/release/v2_residue_absence_test.dart` | DONE |
| 4 | `zorphy_annotation` depends only on `crypto` and `meta` | `zorphy/test/release/v2_residue_absence_test.dart` | DONE |
| 5 | The surviving patch algebra and descriptor identity API stay green | `zorphy/test/runtime/patch_algebra_evaluated_test.dart`, `zorphy/test/runtime/patch_base_evaluated_test.dart`, `zorphy_annotation/test/patch_collections_test.dart`, `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` | DONE |
| 6 | The three packages stay version-locked at `3.9.0` | `scripts/check_version_sync.sh`, `zorphy/test/release/version_sync_test.dart` | DONE |
