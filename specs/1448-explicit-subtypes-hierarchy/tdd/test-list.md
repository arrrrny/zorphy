---
feature: 1448-explicit-subtypes-hierarchy
loop: outside-in
spec_criteria: 5
suite_baseline: green
---
# Test List — 1448: wire `explicitSubTypes` + fix cross-package / diamond / mixed inheritance

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a parent's `explicitSubTypes` wires the child and un-leaves the parent | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver_test.dart` |
| R2 | `explicitSubTypes` naming a non-archetype is refused with E002, not dropped | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver_test.dart` |
| R3 | a cross-package archetype parent outside the resolved graph is refused with E002 | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver_test.dart` |
| R4 | a diamond of archetype parents is refused with E002 | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/resolver_graph_checks_test.dart` |
| R5 | mixed archetypes (entity + value) are refused with E002 | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/resolver_graph_checks_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `explicitSubTypes` agreeing with an `implements` edge is idempotent (no false E002) | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver_test.dart` |
| N2 | a single chain (`extends $Mid implements $Root`) is not a diamond | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/resolver_graph_checks_test.dart` |
| N3 | a foreign disjoint NON-nearest ancestor is refused with cross-package E002 | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver_test.dart` |
| N4 | the E002 link-refusal message names the refused parent, not the kept one | #1448 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/resolver_graph_checks_test.dart`, `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` |
