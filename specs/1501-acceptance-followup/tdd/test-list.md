# TDD Test List — 1501: split builder_core.dart under the LOC ceiling

Feature: `zorphy/lib/src/shared_part_builder/builder_core.dart` (785 LOC) is
split into cohesive siblings — `builder_core_graph.dart` (374, the
package-graph helpers + `_ZorphySharedPartBuilderGraph` extension) and
`builder_core_build.dart` (327, the build orchestration + IR-cache methods) —
with the class shell left at 91 LOC, all under the 600 LOC `module_size_test`
ceiling (#1463). Pure relocation, no behavior change. RED evidence lives in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `builder_core.dart` is under the 600 LOC module ceiling (the split removes it from the module_size failure) | `zorphy/test/release/module_size_test.dart` | COMPLETE |
| 2 | The pre-existing shared-part suite (build/cache/graph paths) stays green | `zorphy/test/shared_part_builder/`, `zorphy/test/shared_part_builder_test.dart`, `zorphy/test/shared_part_builder_emission_test.dart` | COMPLETE |
| 3 | The new paired tests for the two new parts pass | `zorphy/test/shared_part_builder/builder_core_graph_test.dart`, `zorphy/test/shared_part_builder/builder_core_build_test.dart` | COMPLETE |
| 4 | The split is clean under analyze | `zorphy/lib/src/shared_part_builder.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: cycle 1 RED — `module_size_test.dart` failed listing
`builder_core.dart: 785` (the residual `entity_template_generator.dart: 740`
is a pre-existing, out-of-scope file documented in the cycle-log); GREEN after
the disjoint line-range split (reconstruction purity: every original line
accounted for exactly once except three dropped non-code lines and
static-field qualification), with 57 pre-existing + 5 new paired tests green.

## Not in this PR (named, not silently dropped)

- `entity_template_generator.dart` (740 LOC) — pre-existing at the base,
  outside #1501's scope, documented rather than fixed here.
- Full-suite run — the cycle-log records the sliced runs and clean analyze.