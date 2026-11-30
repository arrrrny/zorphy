# TDD Test List — 463: cross_entity_import_detector.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy/lib/src/analysis/cross_entity_import_detector.dart` with spawn-free source
fixtures.

**Per-file net-gain (why this file joins the sweep):** adding
`cross_entity_import_detector.dart` as an in-scope file grows every other
in-scope PR's `mutation_gate` wall time by this file's sweep cost (observed
35–46 min per run), but one CI run here buys **101 killed mutants** for a
previously unscored file (148 baseline − 22 survivors, then 101/101 after the
fixture correction). The README's stated direction is all-file rollout; this
header records the per-file trade so the next file does not have to re-derive it.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Empty and non-Zorphy sources return an empty result | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 2 | Self references are excluded in abstract and concrete forms | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 3 | Nullable, final, generic, map, and duplicate sibling references are detected | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 4 | Canonical and caller-supplied imports satisfy detection | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 5 | Guidance comments preserve the exact stable header and import lines | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 6 | Import scanning handles quotes, comments, strings, escapes, boundaries, and malformed input | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 7 | Snake-case conversion preserves acronym and digit behavior | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 8 | Final format-aware sweep kills every generated mutant | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` (suite) + `mutation_gate` CI job (`.github/workflows/ci.yaml`) | COMPLETE |
