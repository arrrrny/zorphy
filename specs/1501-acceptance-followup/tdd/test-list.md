---
feature: 1501-acceptance-followup
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1501: acceptance follow-up — split `builder_core.dart` under the LOC ceiling

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `builder_core.dart` is split into cohesive sibling parts (`builder_core_graph.dart`, `builder_core_build.dart`) so every hand-written module stays under the 600-LOC ceiling | #1501 | unit | DONE | `zorphy/test/release/module_size_test.dart` |
| R2 | the split is pure relocation: the pre-existing shared-part suite and the new paired tests all pass with identical behavior | #1501 | unit | DONE | `zorphy/test/shared_part_builder_test.dart`, `zorphy/test/shared_part_builder_emission_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the package-graph extension keeps `_packageRoot`/`_packageGraph`/`_enumerateLibGraph`/`_samePackageClosure`/`_topmostLocalRoots` behavior | #1501 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_graph_test.dart` |
| N2 | the build extension keeps `_build`/`_validatePartDirective` and the IR-cache methods (`resolveWithCache`, `_closureDigestKey`) behavior | #1501 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_build_test.dart` |
