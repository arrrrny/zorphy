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

The failure names exactly the three sources the issue reports, and nothing
else in the table is above the ceiling.

**GREEN:** after the three partitions and a re-measured table, the same
command passes (recorded below when reached).
