# Spec 1050 — TDD cycle log

Feature: every row of the mutation weights table under `idealSliceMutants`
(issue #1049). Commands run from `zorphy/` unless stated.

---

## Cycle 1 — the whole-table slice ceiling

Behavior: `mutation_weights_inventory_test.dart` asserts the ideal-slice
ceiling over the WHOLE weights table (it was scoped to the patch-wire family,
with a comment naming the three exceptions).

**RED evidence (commands run):**

```
$ dart test -j 2 test/release/mutation_weights_inventory_test.dart
00:00 +1 -1: every scoped source stays under the ideal slice no source carries more than the ideal slice [E]
  Expected: empty
    Actual: [
              MapEntry(lib/src/emission/polymorphic_patch_emitter.dart: 237),
              MapEntry(lib/src/helpers.dart: 166),
              MapEntry(lib/src/parser/hierarchy_resolver.dart: 225)
            ]
  the shard that owns one of these files cannot finish faster than its mass, so the whole slice is pinned at that floor (ideal 160 mutants). Partition the stages into a smaller `part` instead of inlining them:
  lib/src/emission/polymorphic_patch_emitter.dart 237
  lib/src/helpers.dart 166
  lib/src/parser/hierarchy_resolver.dart 225
00:00 +2 -1: Some tests failed.
```

`dart test -j 2 test/release/mutation_weights_inventory_test.dart → 00:00 +2 -1: Some tests failed.`

The failure names exactly the three sources the issue reports, and nothing
else in the table is above the ceiling.

**GREEN:** after the three partitions and a re-measured table, the same
command passes:

```
$ dart test -j 2 test/release/mutation_weights_inventory_test.dart
00:00 +1: every scoped source stays under the ideal slice no source carries more than the ideal slice
00:00 +2: every scoped source stays under the ideal slice the patch-wire partition keeps its facade plus four stage parts
00:00 +3: All tests passed!
```

---

## Cycle 2 — re-measuring the table (the census, not a hand edit)

Each family was swept with the census before and after its partition, from
`zorphy/`, with a manifest scoped to that family:

```
$ bash ../scripts/mutation_gate.sh --measure-weights <table> --out <dir> --scope <family-scope.xml>
mutation_gate: measured N mutants across M file(s) -> <table>
```

| Family | Before | After (per file) |
| --- | ---: | --- |
| helpers | 167 | `helpers.dart` 14, `enum_names` 2, `field_cast` 12, `patch_class` 106, `type_text` 31 |
| hierarchy_resolver | 358 (table said 225 — stale) | facade 151, `node_reader` 139, `resolve_phases` 68 |
| polymorphic_patch_emitter | 316 (table said 237 — stale) | facade 49, `member_stage` 123, `wire_stage` 144 |

The two stale rows are why the census, not the old table, is the measurement:
the committed counts predated later growth of both files. Every row is now
under `idealSliceMutants = 160`.

## Behavior preservation

The partitions only move declarations between files of the same library
(`part`/`part of`) and turn moved class statics into top-level functions or
extension members. The covering suites stayed green after each move:
`test/parser` + `test/runtime/hierarchy_resolver_evaluated_test.dart` (143
passed), `test/emission/polymorphic_patch_emitter_test.dart` +
`test/runtime/polymorphic_patch_emitter_evaluated_test.dart` + the patch
goldens (196 passed), `test/runtime/helpers_evaluated_test.dart` +
`test/generation/function_type_patch_test.dart` (81 passed).
