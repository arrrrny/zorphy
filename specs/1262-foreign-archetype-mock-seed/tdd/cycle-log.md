# TDD Cycle Log — 1262: a foreign-package archetype field seeds through its MockData

Scope: `foreignMockContracts` in `zorphy/lib/src/shared_part_builder.dart`,
`ArchetypeComposer.compose` and its `_mockContracts` helper
(`zorphy/lib/src/emission/archetype_composer/`), and
`zorphy/test/emission/issue_1262_foreign_archetype_mock_seed_test.dart`.

The behaviour under change is a capability: a field typed with the CONCRETE
class of an archetype generated in another package (`ZfaMoney`) had no seed,
so the whole node refused to construct even though that package ships
`ZfaMoneyMockData`. `_contractSeedType` knew only a bare `$` contract, a
contract of this run, and a registered interface.

## Cycle 1 — RED

The regression test resolves a `money.dart` fixture (a `@ZorphyValue`
`$ZfaMoney` contract, its concrete `ZfaMoney`, `ZfaMoneyMockData`, and a
non-archetype `Plain`/`PlainMockData`) plus a `wallet.dart` that imports it,
builds the hierarchy from `wallet.dart` ALONE (so money is as foreign as
`zuraffa_core` in the report), composes the wallet part and RUNS it.

**RED evidence (commands run, outputs excerpted):**

```bash
cd zorphy && dart test -j 1 test/emission/issue_1262_foreign_archetype_mock_seed_test.dart
```

  → `00:10 +0 -1: a foreign archetype field seeds through its MockData [E]`

```text
  Expected: <0>
    Actual: <255>
  Unsupported operation: WalletMockData has no seedable value: balance is ZfaMoney, which this emitter cannot seed
00:10 +0 -1: Some tests failed.
```

## Cycle 2 — GREEN

`foreignMockContracts(library, ir)` scans the payload fields of the nodes the
library emits, and for every identifier in a field's type spelling resolves
`$<Name>` (the archetype proof) and `<Name>MockData` in the emitting library's
scope. Both must resolve, so an import combinator or a shadowing declaration
keeps the name out instead of emitting a reference that cannot compile. The
set threads through `ArchetypeComposer.compose` into
`MockFixtureEmitter.emit(knownContracts:)`; the emitter already renders
`<Type>MockData.single(seed: …, depth: depth + 1)` for a known contract, so no
seed-helper change was needed.

The regression file carries three tests:

1. the reported shape — the foreign library is imported plainly;
2. a `show` combinator that hides `$ZfaMoney` while exposing
   `ZfaMoney`/`ZfaMoneyMockData` — the archetype proof falls back to the
   MockData's own library scope;
3. the money library resolved into the SAME hierarchy — `ZfaMoney` is then a
   contract of this run and the foreign set must stay empty.

**GREEN evidence (the same command, run after the change):**

  → `00:14 +3: All tests passed!`

**No-regression slice** (`dart test -j 2`, the mock/seed pair suites, the
composer and shared-part builder suites), green: `02:33 +62: All tests
passed!` The wire-capability matrix and the shared-part/composer suites were
re-run after the final source edit (result recorded in the PR body's
`sliced:` line).
