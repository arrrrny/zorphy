# Cycle log — #1729 grouped-part fixes applied to #1730 (pool task 077664bd-9d73-4388-8c73-a36aef925943)

Scope: `zorphy/lib/builder.dart`,
`zorphy/lib/src/shared_part_builder.dart`,
`zorphy/lib/src/shared_part_builder/builder_core_build.dart`,
`zorphy/lib/src/shared_part_builder/grouped_parts.dart`,
`zorphy/build.yaml`, and the paired/added tests. Resolves the review findings
on PR #1730 (F1 split trigger, undeclared grouped outputs, mutation-scope
registration, paired tests, stale docs).

## F1 — grouped-part split triggered on total-over-cap, not family-over-cap

The planner split whenever the **total** output crossed the cap, so an
un-migrated library whose total passed 4000 but whose every sealed family was
under it took the grouped path and failed closed — a regression vs the
pre-#1729 single-part behavior and the documented contract
("When no family exceeds the cap the plan holds one part"). Fixed in
`planGroupedParts`: the plan splits only when a sealed family/bucket exceeds
the cap; otherwise it holds one part (the single colocated output). A boundary
test pins it (total over cap, every family under cap, single directive →
single part, byte-identical to the disabled-threshold build).

**RED evidence** (buggy planner, 20 families @ default 4000 cap, single
directive — the total crosses the cap but no family does):

```
$ dart test -j 2 test/shared_part_builder/grouped_parts_test.dart -n "F1"
00:11 +0 -1: F1: total over cap with every family under cap still emits the single colocated part ... [E]
  Library .../lib/nodes.dart is built by zorphy with grouped parts but does not
  declare nodes.zorphy.part1.dart, nodes.zorphy.part2.dart, nodes.zorphy.part3.dart.
  Add the grouped part directives ... or lower/disable the split with the
  `grouped_part_threshold` builder option.
→ Some tests failed.
```

**GREEN** (fixed planner, same fixture):

```
$ dart test -j 2 test/shared_part_builder/grouped_parts_test.dart
00:21 +4: All tests passed!
```

## Undeclared grouped outputs (build_runner rejected the writes)

`buildStep.writeAsString` to `<library>.zorphy.partN.dart` was not a declared
output: build_runner 2.17.2 `_checkOutput` (build_step_impl.dart) throws
`UnexpectedOutputException` for any write outside `allowedOutputs`, and
`build.yaml` declared only `.zorphy.dart`. The unit-test
`CapturingBuildStep.allowedOutputs` is empty (does not enforce), which is why
the bug hid from the unit suite. Fixed by declaring grouped outputs up to a
bound in both the builder's `buildExtensions` and `build.yaml.build_extensions`
(build_runner's `build_extensions` is static while the part count is
input-dependent), with a fail-closed cap (`kMaxGroupedParts = 64`) so a plan
beyond the bound errors instead of writing an undeclared output. Verified by a
real `build_runner build` over a grouped fixture (writes N parts, build
succeeds) and by the `grouped dispatch` paired test. Source-level proof of the
old failure: build_runner `_checkOutput` throws for undeclared outputs.

## Mutation scope + paired tests + docs

- `zorphy/mutation-scope.xml`: added `grouped_parts.dart` (sweepable pure
  planning logic) and a rung grading the three shared-part-builder paired test
  files (a scoped file is graded by a declared command — rule 13).
- `zorphy/test/builder_test.dart` (new pair for `lib/builder.dart`): option
  validation (unknown key / malformed threshold fail closed) and threshold
  forwarding through `zorphyBuilder`.
- `zorphy/test/shared_part_builder_test.dart`: `groupedPartThresholdFromOptions`
  cases + an entrypoint forwarding test.
- `zorphy/test/shared_part_builder/builder_core_build_test.dart`: grouped-dispatch
  and directive-validation tests.
- `zorphy/lib/builder.dart`: corrected the stale
  `zorphyBuilderWithPlugins` doc ("non-empty config still rejected" → only
  unknown keys are rejected).
- `zorphy/lib/src/shared_part_builder/grouped_parts.dart`: corrected the
  `_helperAliases` doc (lists all 5 suffixes).

## Sliced verification

Ran the findings-named tests + the three paired files + `builder_test.dart`;
`dart format` clean on touched paths; package-wide
`dart analyze --fatal-warnings`; `scripts/tdd_artifact_gate.sh`;
`mutation_scope_inventory_test.dart`. Full suite deferred to the merge gate.