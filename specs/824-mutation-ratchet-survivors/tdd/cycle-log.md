# TDD Cycle Log — 824: mutation ratchet survivors

Scope: the three files the ratchet promoted and reverted after the sweep came
back with survivors.

- `zorphy/lib/src/canonical_json.dart` (2 measured mutants)
- `zorphy/lib/src/contract_test/zorphy_contract_spec.dart` (1 measured mutant)
- `zorphy/lib/src/merge/merge_types.dart` (1 measured mutant)

Per `AGENTS.md` rule 8 a survivor is a missing assertion or a source shape that
hides the change, never a new backlog entry. All four are observable, so the
remediation is the kill set below; no source was reshaped.

## Cycle 1 — RED: the four mutants survive the current suite

The one-file manifest used the package's own sweep command
(`bash ../scripts/mutation_test_command.sh`), so it grades exactly what the
ratchet grades.

```bash
cd zorphy
dart run mutation_test /tmp/issue-824-red-scope.xml -f all -o /tmp/issue-824-red-out
```

**RED evidence:**

```text
Found 4 mutations in 3 source files!
lib/src/canonical_json.dart : 2 mutations
FAILED: 2/2 (100.00%) mutations were not detected!
lib/src/contract_test/zorphy_contract_spec.dart : 1 mutations
FAILED: 1/1 (100.00%) mutations were not detected!
lib/src/merge/merge_types.dart : 1 mutations
FAILED: 1/1 (100.00%) mutations were not detected!
Total tests: 4
Undetected Mutations: 4 (100.00%)
Timeouts: 0
Not covered by tests: 0
Elapsed: 0:05:53.671686
Success: false, Quality rating: F
```

The four survivors, as the report names them:

| File | Line | Mutant |
|---|---|---|
| `canonical_json.dart` | 36 | `contains(base) \|\| contains(trimmed)` → `contains(base) && contains(trimmed)` |
| `canonical_json.dart` | 36 | `contains(base) \|\| contains(trimmed)` → `contains(base) \|\| !(contains(trimmed))` |
| `contract_test/zorphy_contract_spec.dart` | 54 | `'/${wireKey ?? name}'` → `'*${wireKey ?? name}'` |
| `merge/merge_types.dart` | 57 | `'Conflict at line ${line + 1}: …'` → `${line - 1}` |

## Cycle 2 — GREEN: the kill set

Three survivor tests, one per source, under `test/runtime/` (the sweep's test
target):

- `canonical_json_survivors_test.dart` — a parametrized container
  (`List<int>`) must pass on its base name, which pins the or-arm; a
  non-canonical type (`DateTime`) must be rejected, which pins the exact-text
  arm as a real membership check rather than a negation.
- `zorphy_contract_spec_survivors_test.dart` — the default pointer path is
  `/name`, `/wireKey`, and an explicit pointer is kept verbatim.
- `merge_types_survivors_test.dart` — the conflict message renders the
  1-based line (`line: 4` → `line 5`; `line: 0` → `line 1`, never `-1`).

```bash
cd zorphy
dart test -j 2 test/runtime/canonical_json_survivors_test.dart \
  test/runtime/merge_types_survivors_test.dart \
  test/runtime/zorphy_contract_spec_survivors_test.dart
```

```text
00:00 +9: All tests passed!
```

## Cycle 3 — VERIFY: the sweep kills all four

The same one-file manifest, re-run against the kill set:

```bash
cd zorphy
dart run mutation_test /tmp/issue-824-red-scope.xml -f all -o /tmp/issue-824-green-out
```

```text
Found 4 mutations in 3 source files!
lib/src/canonical_json.dart : 2 mutations
OK: 0/2 (0.00%) mutations were not detected!
lib/src/contract_test/zorphy_contract_spec.dart : 1 mutations
OK: 0/1 (0.00%) mutations were not detected!
lib/src/merge/merge_types.dart : 1 mutations
OK: 0/1 (0.00%) mutations were not detected!
Total tests: 4
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Elapsed: 0:04:37.316006
Success: true, Quality rating: A
```

The ratchet's next pass re-promotes this batch with these assertions in place;
the promotion itself is the ratchet's job, so `mutation-scope.xml` and the
backlog are untouched by this change.
