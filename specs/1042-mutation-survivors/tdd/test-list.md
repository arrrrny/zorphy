# TDD Test List — 1042: the ten survivors of the 100% mutation gate

Feature: an assertion (or, for one, a reshape) that kills each of the ten mutants
CI run 49064739574 reported, without widening, narrowing or excluding any file's
mutation scope. RED evidence for the ten hand-applied pairs lives in
`tdd/cycle-log.md`; the requirement they answer is `spec.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The `Patch` deprecation message keeps its replacement name and its `3.9.0` removal version | `zorphy_annotation/test/deprecation_notices_test.dart` | COMPLETE |
| 2 | `ListUpsert.hashCode` folds `(index, key, value)` in declaration order, keyed and unkeyed | `zorphy_annotation/test/patch_collections_test.dart` (`ListUpsert identity`) | COMPLETE |
| 3 | A non-finite double is rejected with the `a non-finite double has no wire form` diagnostic, not just an `ArgumentError` | `zorphy/test/runtime/patch_base_evaluated_test.dart` | COMPLETE |
| 4 | `zorphyWireMaxDepth` is 64, a mirrored no-argument `toWire()` succeeds at the bound and fails past it, and a caller can narrow it | `zorphy_annotation/test/archetype_bases_test.dart` | COMPLETE |
| 5 | The `MergeMode` deprecation message names `shared-part` | `zorphy_annotation/test/deprecation_notices_test.dart` | COMPLETE |
| 6 | The `MergeMode` deprecation message promises removal in `3.9.0` | `zorphy_annotation/test/deprecation_notices_test.dart` | COMPLETE |
| 7 | `@ZorphyIndex(42)` is malformed (the scalar branch refuses a non-Symbol); a `null` list entry is malformed while its valid siblings survive | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` (`flags a …`) | COMPLETE |
| 8 | `isComputedMember` answers true for an own or ancestor-computed name and false for any other | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` (`ZorphyNodeIr.isComputedMember`) | COMPLETE |
| 9 | The `MergeOrchestrator` deprecation message names `shared-part` | `zorphy/test/runtime/merge_orchestrator_survivors_test.dart` | COMPLETE |
| 10 | The `MergeOrchestrator` deprecation message promises removal in `3.9.0` | `zorphy/test/runtime/merge_orchestrator_survivors_test.dart` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A whole-repo mutation sweep.** The machine is loaded and a full shard is
  hours; the ten hand-applied RED/GREEN pairs are the evidence, exactly as the
  task requires. The CI gate re-sweeps the scope on the next run.
- **A new manifest entry.** No lib source was added or removed; the one source
  change is inside a file already declared in `zorphy/mutation-scope.xml`, and
  no exclusion or backlog entry was touched.
- **Tests in `zorphy/test/release/` or `zorphy/test/parser/` for the `zorphy`
  survivors.** They would be true and would grade nothing: the scope's ladder
  runs `test/runtime` for these files, which is why the pins live there.
