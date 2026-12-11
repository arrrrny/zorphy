# TDD Cycle Log — 985: mutation ratchet survivors

Scope: the three files the ratchet promoted and reverted after the sweep came
back with survivors (52 measured mutants).

- `zorphy/lib/builder.dart` (4 measured mutants)
- `zorphy/lib/src/contract_test/zorphy_contract_test_builder.dart` (24)
- `zorphy/lib/src/merge/ast_diff.dart` (24)

Per `AGENTS.md` rule 8 a survivor is a missing assertion or a source shape that
hides the change, never a new backlog entry. The kill set is below; the one
source reshape is `_readTypeOverrides` -> `readTypeOverrides`, so the
type-override filter is assertable directly instead of hidden behind the
builder factory. `mutation-scope.xml` and `mutation-sweep-backlog.txt` are
untouched: the ratchet re-promotes the batch itself.

## Cycle 1 — RED: the survivors are not killed by the covering tests

A per-file manifest ran each file against the test target that covers it today
(the full `test/runtime` ladder costs ~1.5 min per survivor because every
survivor pays the analyzer leg, so the RED pass was narrowed to the covering
target; the GREEN pass below uses the scope's own command).

```bash
cd zorphy
dart run mutation_test /tmp/issue-985-57e5067e-06d2-4c4f-a369-8f85f7065e38-red-builder.xml -f all -o <out>   # dart test -j 2 test/cli/build_contract_test.dart
dart run mutation_test /tmp/issue-985-57e5067e-06d2-4c4f-a369-8f85f7065e38-red-contract.xml -f all -o <out>  # dart test -j 2 test/contract_test/zorphy_contract_test_builder_test.dart
dart run mutation_test /tmp/issue-985-57e5067e-06d2-4c4f-a369-8f85f7065e38-red-astdiff.xml -f all -o <out>   # dart test -j 2 test/runtime/merge_orchestrator_test.dart
```

**RED evidence (behaviour-preserving):**

```text
lib/builder.dart : 4 mutations
FAILED: 1/4 (25.00%) mutations were not detected!
Undetected Mutations: 1 (25.00%)
Elapsed: 0:01:35.658454
Success: false, Quality rating: C

lib/src/contract_test/zorphy_contract_test_builder.dart : 24 mutations
FAILED: 7/24 (29.17%) mutations were not detected!
Undetected Mutations: 7 (29.17%)
Elapsed: 0:02:14.911472
Success: false, Quality rating: C

lib/src/merge/ast_diff.dart : 24 mutations
FAILED: 5/24 (20.83%) mutations were not detected!
Undetected Mutations: 5 (20.83%)
Elapsed: 0:01:42.153542
Success: false, Quality rating: C
```

The survivors, as the reports name them:

| File | Line | Mutant |
|---|---|---|
| `builder.dart` | 22 | `join(', ')` -> `join(',')` |
| `contract_test/zorphy_contract_test_builder.dart` | 40 | `key.isNotEmpty` -> `!(key.isNotEmpty)` |
| `contract_test/zorphy_contract_test_builder.dart` | 41 | `value.isNotEmpty` -> `!(value.isNotEmpty)` |
| `contract_test/zorphy_contract_test_builder.dart` | 90 | the generic `skipped` list -> `[]..sort()` |
| `contract_test/zorphy_contract_test_builder.dart` | 92 | `&&` -> `\|\|` / negated `startsWith` |
| `merge/ast_diff.dart` | 39 | the removed-declaration entry |
| `merge/ast_diff.dart` | 70 | the added-declaration entry |
| `merge/ast_diff.dart` | 94 | `imports/comments` -> `imports*comments` |
| `merge/ast_diff.dart` | 115 | `top-level` -> `top+level` |

## Cycle 2 — GREEN: the kill set

Three survivor tests under `test/runtime/` (the sweep's test target):

- `builder_survivors_test.dart` — a configured builder rejects its options
  and names them with `', '`, the empty one builds, and the barrel re-exports
  the contract-test builder.
- `zorphy_contract_test_builder_survivors_test.dart` — the exact
  `buildExtensions` mapping, unsupported-option rejection, the type-override
  filter (non-empty string pairs only), and the generic-archetype placeholder
  naming only generic `$` archetypes.
- `ast_diff_survivors_test.dart` — removed/added declaration entries and the
  exact header / top-level-span descriptions.

```bash
cd zorphy
dart test -j 2 test/runtime/builder_survivors_test.dart \
  test/runtime/ast_diff_survivors_test.dart \
  test/runtime/zorphy_contract_test_builder_survivors_test.dart
```

```text
00:03 +12: All tests passed!
```

## Cycle 3 — VERIFY: the sweep kills every mutant

The scope's own command (`bash ../scripts/mutation_test_command.sh`, the
`test/runtime` ladder), re-run against the kill set:

```bash
cd zorphy
dart run mutation_test /tmp/issue-985-57e5067e-06d2-4c4f-a369-8f85f7065e38-red-scope.xml -f all -o <out>
```

```text
Found 53 mutations in 3 source files!
lib/builder.dart : 4 mutations
OK: 0/4 (0.00%) mutations were not detected!
lib/src/contract_test/zorphy_contract_test_builder.dart : 25 mutations
OK: 0/25 (0.00%) mutations were not detected!
lib/src/merge/ast_diff.dart : 24 mutations
OK: 0/24 (0.00%) mutations were not detected!
  --- Results ---
Test group statistics:
  Group : test, Found mutations: 53

Total tests: 53
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Elapsed: 1:05:02.758374
Success: true, Quality rating: A
```

(The batch measures 53 mutants after the `readTypeOverrides` seam rather than
the 52 the ratchet reported: the reshaped line carries one more mutation site.
Both sweeps grade the same three files.)

The ratchet's next pass re-promotes this batch with these assertions in place;
the promotion itself is the ratchet's job, so `mutation-scope.xml` and the
backlog are untouched by this change.
