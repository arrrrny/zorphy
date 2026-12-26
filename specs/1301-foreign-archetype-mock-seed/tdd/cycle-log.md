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

## Cycle 3 — RED/GREEN: #1301 hardening (declaring-library identity) + isolation

Follow-up to the review findings on #1315. Two gaps were found and closed:

1. `_isZorphyGeneratedArchetype` matched the archetype bases by NAME resolved in
   the concrete's library scope, so a foreign library that declared its own
   `ZorphyValueBase` and implemented it with a non-archetype class (alongside a
   parseable annotated `$Plain` and assignable MockData) was wrongly accepted
   and registered. It now matches the canonical bases by DECLARING-LIBRARY
   identity (the base must be declared in `zorphy_annotation`), so a local
   look-alike is refused.

**RED evidence (the new refusal test against the old name-only source):**

```bash
cd zorphy && dart test -j 2 test/shared_part_builder_test.dart --name "local look-alike base"
```

  → 00:13 +0 -1: foreignMockContracts a local look-alike base is not a zorphy archetype (#1301 hardening) [E]

  Expected: empty
    Actual: Set:['Plain']

  → 00:13 +0 -1: Some tests failed.

(The old code accepted the look-alike — `Plain` was registered as a foreign
seed — which is the bug.)

**GREEN evidence (the same command, run after the declaring-library fix):**

```bash
cd zorphy && dart test -j 2 test/shared_part_builder_test.dart --name "local look-alike base"
```

  → 00:11 +1: All tests passed!

2. The emission fixture's `Plain` refusal was asserted at the CONTRACT lookup
   (no `$Plain` contract existed), not the archetype check. The isolation lives
   in a new unit test, "a non-archetype with a parseable contract is refused at
   the archetype check, not the contract lookup", which gives `Plain` a parseable
   `$Plain` contract and a sibling MockData so the contract lookup passes and
   only the archetype check can refuse it. (money.dart is resolved, not built, so
   the annotated `$Plain` emits no clashing concrete.)

Note on the emission test: the reviewer's same-library fixture (a parseable
`$Plain` beside the hand-written non-archetype `Plain`) was attempted in
`issue_1301_..._test.dart` and CONFIRMED to clash — the generator then treats
`Plain` as a codec node and emits `Plain.fromWire`/`toWire`/`copyWith` wiring
against the empty hand-written `Plain`, producing broken generated code. The
emission test builds for real, so it cannot host that fixture without the clash;
the isolation is therefore the unit test above, and the emission test retains
the end-to-end runtime refusal (reverted to its original, still-green form).

No-regression slices (all green, `dart test -j 2`):

- `test/shared_part_builder_test.dart` (whole file) — both new tests pass and
  every pre-existing refusal/acceptance still passes.
- mock-seeding slice: `issue_1301`, `issue_1262`, `issue_1084_cross_library_union_mock_seed`,
  `mock_fixture_emitter_test` → green.
## Cycle 4 — GREEN: Entity/Union generated-concrete seeding coverage (review nitpick)

Review nitpick on PR #1315 (CodeRabbit, 2026-12-24T12:08:40Z): the
generated-concrete coverage exercised only the `ZorphyValueBase` base; the
`ZorphyEntityBase` / `ZorphyUnionBase` branches of `_archetypeBaseNames`
(shared_part_builder.dart:536-540) had no visible test. Added two fixtures to
the `foreignMockContracts` group in `zorphy/test/shared_part_builder_test.dart`,
each a foreign package whose concrete implements the canonical base (never the
`$` contract) with a sibling MockData, plus a wallet field typed by it, and a
assertion that the contract is registered:

- `a zorphy-generated entity concrete (ZorphyEntityBase, not the archetype contract) is seeded`
- `a zorphy-generated union concrete (ZorphyUnionBase, not the archetype contract) is seeded`

No lib change: `_isZorphyGeneratedArchetype` already resolved all three bases;
this closes the coverage gap. Removing either base from `_archetypeBaseNames`
now fails these two tests.

**GREEN evidence:**

```bash
cd zorphy && dart test test/shared_part_builder_test.dart
```
  → `00:01:06 +28: All tests passed!` (incl. the two new entity/union cases;
  all pre-existing refusals still pass)

`dart format --set-exit-if-changed` clean on the touched path; `dart analyze`
on it clean.

## Cycle 5 — RED→GREEN: intersect repeated `show` clauses (CodeRabbit finding on #1365)

CodeRabbit on PR #1365 (`contract_visibility.dart:235`): `_combinatorsExpose`
combined successive `show` clauses with `||`, but Dart intersects them — a name
must be in EVERY clause, so a name hidden by a later clause was wrongly
exposed. The test helper also resolved only `[root]`, so the hidden node never
entered the IR and the negative assertion passed without exercising the filter.

**RED evidence (commands run, outputs excerpted):** the regression test and the
multi-library IR helper were added against the old `||` implementation:

```bash
cd zorphy && dart test test/shared_part_builder/contract_visibility_test.dart
```
  → `00:10 +1 -1: combinatorsExpose intersects repeated show clauses [E]`
  ```
  Expected: not contains 'SiblingMockData'
  Actual: Set:['Holder', 'Sibling', 'SiblingMockData']
  ```
  → `Some tests failed.`

(The union admitted `SiblingMockData`, which the second `show` clause hides.)

**GREEN step.** `_combinatorsExpose` now starts `shown = true` and combines
each clause with `&&` (intersecting), and the test builds the IR from both
libraries in one analysis session and asserts the sibling is present in the IR
before the exclusion check.

**GREEN evidence:**

```bash
cd zorphy && dart test test/shared_part_builder/contract_visibility_test.dart
```
  → `00:13 +3: All tests passed!`
