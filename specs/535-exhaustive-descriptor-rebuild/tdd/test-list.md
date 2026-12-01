# TDD Test List — 535: exhaustive descriptor rebuild switch + descriptor orphan

Feature: fix `zorphy/lib/src/emission/entity_descriptor_generator.dart` so a
sealed root with a generic leaf below an intermediate emits an exhaustive
`switch (entity)` (a `_ => entity` wildcard for the pruned generic leaf), and a
node occupying every candidate descriptor field name emits no unreachable
`_<Entity>Descriptor` orphan. Companion to
`specs/535-exhaustive-descriptor-rebuild/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A sealed root rebuilds through a switch over concrete leaves below intermediates, with a `_ => entity` wildcard for the pruned generic leaf (no `non_exhaustive_switch_expression`) | `zorphy/test/runtime/entity_descriptor_generator_test.dart` | DONE |
| 2 | A node occupying every candidate field name gets no registry field and no orphan `_<Entity>Descriptor` class (no `unused_element`) | `zorphy/test/runtime/entity_descriptor_generator_test.dart` | DONE |

## Notes

- The RED is the wildcard assertion (`does not contain '_ => entity'`) plus the
  orphan `_CDescriptor` still emitted, against the base (unfixed) generator.
- Regression coverage: `test/emission/entity_descriptor_test.dart` (AOT compile +
  run of real build_runner output) and `test/plugin/v3_plugin_pipeline_test.dart`.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.