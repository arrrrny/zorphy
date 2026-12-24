# TDD Cycle Log — 1301: a foreign zorphy-generated concrete seeds through its MockData

Scope: `_foreignMockSeeds` and the new `_isZorphyGeneratedArchetype` helper in
`zorphy/lib/src/shared_part_builder.dart`, plus
`zorphy/test/emission/issue_1301_foreign_archetype_mock_seed_test.dart` and the
`foreignMockContracts` group in `zorphy/test/shared_part_builder_test.dart`.

The behaviour under change is a recognition fix: `_foreignMockSeeds` rejected a
field typed with a concrete archetype generated in ANOTHER package whenever the
concrete did not implement its `$` contract — but zorphy's own generated class
never does (`final class ZfaMoney implements ZorphyValueBase,
ZorphyBoundedWireEncodable`), so a real generated foreign archetype was refused
even though that package ships `ZfaMoneyMockData`. The #1262 fixture passed only
because it hand-wrote `implements $ZfaMoney`.

## Cycle 1 — RED

The regression fixture builds the foreign package for REAL: `money.dart` holds
only the `$ZfaMoney` contract, the real `zorphyBuilder` generates
`money.zorphy.dart` (concrete `ZfaMoney` implementing `ZorphyValueBase`, never
`$ZfaMoney`, plus `ZfaMoneyMockData`), then the wallet part is composed and the
program RUN.

**RED evidence (commands run, outputs excerpted):**

```bash
cd zorphy && dart test -j 2 test/emission/issue_1301_foreign_archetype_mock_seed_test.dart
```

  → `00:13 +0 -1: a foreign archetype generated in another package seeds through its MockData [E]`

```text
  Unsupported operation: WalletMockData has no seedable value: balance is ZfaMoney, which this emitter cannot seed
```

(The fixture's own guards confirmed the generated shape first: the money part
carries `implements ZorphyValueBase` and `class ZfaMoneyMockData`, and the
wallet part compiled — the failure is the runtime seed, exactly the issue's
symptom.)

## Cycle 2 — GREEN

Fix in `_foreignMockSeeds`: the concrete is accepted when it is the contract, a
subtype of it, OR a zorphy-generated archetype (one of its supertypes is
`ZorphyValueBase` / `ZorphyEntityBase` / `ZorphyUnionBase`, resolved by identity
from the concrete's library scope). The existing assignability check on
`single`/`maybeSingle` return types still proves the seed fits the field, so the
shadowing refusals (local class shadowing the MockData or the archetype, a
non-assignable `maybeSingle`) are unchanged. A non-archetype (`Plain`, no
`$Plain` contract) stays refused.

**GREEN evidence (the same command, run after the change):**

```bash
cd zorphy && dart test -j 2 test/emission/issue_1301_foreign_archetype_mock_seed_test.dart test/emission/issue_1262_foreign_archetype_mock_seed_test.dart
```

  → `00:31 +3: All tests passed!`

No-regression slices (all green, `dart test -j 2`):

- `test/shared_part_builder_test.dart` (whole file, incl. the extended
  `foreignMockContracts` group: +24) — the new unit test
  "a zorphy-generated concrete (ZorphyValueBase, not the archetype contract) is
  seeded" and "a non-archetype with a MockData is not registered" pass; every
  pre-existing refusal (shadowed MockData, shadowing archetype, non-assignable
  `maybeSingle`, missing `single`/`maybeSingle`, local archetype) still passes.
- mock-seeding slice: `issue_1301`, `issue_1262`, `issue_1084_cross_library_union_mock_seed`,
  `mock_fixture_emitter_test` → `All tests passed!` (+18).
- golden/composer/archetypes slice: `mock_data_golden`, `mock_data_compile`,
  `zorphy_mock_edge_cases`, `archetype_composer` → `All tests passed!` (+50).

`dart format --set-exit-if-changed` clean and `dart analyze` on the three touched
paths: "No issues found!". The wire-capability matrix needs no new row: the fix
changes no field kind's emission on any consumption path — it unblocks a
previously-throwing foreign seed, which is the bug itself.