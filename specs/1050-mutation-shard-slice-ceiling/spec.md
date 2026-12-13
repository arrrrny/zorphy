# Spec 1050 — no shard is pinned by one over-slice file (issue #1049)

Feature: `mutation_test` partitions the 100% gate by FILE, so a shard can never
finish faster than the heaviest file it owns. Three scoped sources were above
the `idealSliceMutants = 160` ceiling and each pinned its shard at roughly two
hours, however many shards the run used:

| Source | Mutants |
| --- | ---: |
| `zorphy/lib/src/emission/polymorphic_patch_emitter.dart` | 237 |
| `zorphy/lib/src/parser/hierarchy_resolver.dart` | 225 |
| `zorphy/lib/src/helpers.dart` | 166 |

## Requirement

Partition each over-slice source into a facade plus cohesive stage files (the
shape `zorphy_annotation/lib/src/patch_wire.dart` + `patch_wire/*.dart` already
uses), re-measure the weights table, and widen
`zorphy/test/release/mutation_weights_inventory_test.dart` from "the patch-wire
family stays under the ideal slice" to the whole table — so
`idealSliceMutants` is a repo-wide claim instead of a note about exceptions.

## Acceptance criteria

1. Every row of `zorphy/mutation-weights.txt` is `<= idealSliceMutants`.
2. Every new source is declared in `zorphy/mutation-scope.xml` and has a
   measured row; no row names an unscoped file.
3. `zorphy/test/release/mutation_weights_inventory_test.dart` asserts the
   ceiling over the whole table (RED first, recorded in `tdd/cycle-log.md`).
4. The behavior is unchanged: the existing parser, emission and runtime suites
   that cover the three sources stay green.

## Not in scope

- Changing `SHARD_COUNT`, the harness timeout, or the gate's grading.
- Excluding any source from the sweep.
