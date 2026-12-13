# TDD Cycle Log — Issue #1084 (cross-library union root mock seeding)

Append-only evidence for the `zorphy/lib/src/emission/archetype_composer.dart`
change carried by `fix/issue-1084`. Companion to the evaluated regression
`zorphy/test/emission/issue_1084_cross_library_union_mock_seed_test.dart`, the
paired unit test in `zorphy/test/emission/archetype_composer_test.dart`, and the
existing mock suites (`issue_1073_mock_hint_seed_test.dart`,
`issue_821_nested_contract_mock_seed_test.dart`, `wire_capability_matrix_test.dart`).

The defect: `MockFixtureEmitter` decides a field is seedable through
`knownContracts`, and `ArchetypeComposer._mockContracts` built that set from
`PolymorphicIr.roots`. The shared-part builder filters roots to the library
being emitted, so a union root declared in an IMPORTED library was absent and a
required field typed as it threw
`Unsupported operation: ProbeDocMockData has no seedable value: loadPhase is
LoadPhase, which this emitter cannot seed`.

---

## Cycle 1 — RED: the cross-library entity mock throws on the pre-fix composer

**Test-first step.** `issue_1084_cross_library_union_mock_seed_test.dart`
resolves a union library and an entity library that imports it, composes each
library the way `_ZorphySharedPartBuilder` does (local roots only, top-level
surfaces scoped to local nodes), then RUNS the two composed parts. It was
written before `_mockContracts` was widened from `ir.roots` to the whole
resolved graph.

**RED evidence** (command run, output excerpted):

- `cd zorphy && dart test test/emission/issue_1084_cross_library_union_mock_seed_test.dart -j 2` → `00:06 +0 -1: Some tests failed.`
  - `Expected: <0>` / `Actual: <255>`
  - `Unhandled exception: Unsupported operation: ProbeDocMockData has no seedable value: loadPhase is LoadPhase, which this emitter cannot seed`
  - `#0 ProbeDocMockData.single (... probe_doc.zorphy.dart:481:5)`

**GREEN step.** `_mockContracts(ir)` now iterates every resolved node
(`ir.nodes.values`) instead of only the walked roots, keeping the same
generic-subtree pruning the codec already applies (`_underGeneric`, extracted
from the codec block into a private method). Each library emits its own nodes'
`<Name>MockData` into its own shared part, so a node imported from a sibling
library is seedable wherever its type is nameable.

**GREEN evidence.**

- `cd zorphy && dart test test/emission/issue_1084_cross_library_union_mock_seed_test.dart -j 2`
  → `00:08 +1: All tests passed!`

## Cycle 2 — the paired unit test and the mock slice stay green

**GREEN evidence (command run, output excerpted):**

- `cd zorphy && dart test test/emission/archetype_composer_test.dart -j 2`
  → `00:17 +9: All tests passed!` (includes
  `arrrrny/zorphy#1084 — an imported union root is a mock contract`)
- `cd zorphy && dart test -j 2 test/emission/issue_1084_cross_library_union_mock_seed_test.dart test/emission/issue_1073_mock_hint_seed_test.dart test/emission/issue_821_nested_contract_mock_seed_test.dart test/emission/composite_key_mock_seed_test.dart test/emission/mock_fixture_emitter_test.dart test/generation/polymorphic_mock_data_test.dart test/golden/mock_data_golden_test.dart test/golden/mock_data_compile_test.dart test/runtime/mock_presets_test.dart test/archetypes/zorphy_mock_edge_cases_test.dart`
  → `00:32 +52: All tests passed!`
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart`
  → `00:23 +21: All tests passed!` (mock seeder matrix row: every Enforced seed
  kind is seeded, never `UnsupportedError`)

## Not run

The full suite is deferred to the merge gate: this change touches one emitter
composer and was verified against the mock slice, the paired composer test and
the wire-capability matrix.
