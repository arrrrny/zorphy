# TDD Test List — 1262: mock fixture emitter cannot seed a field typed with an archetype from another package

Feature: a field whose type is the CONCRETE class of a Zorphy archetype
generated in another package (`ZfaMoney` from `zuraffa_core`) seeds by
recursion through that package's `<Type>MockData` instead of making
`<Root>MockData.single()` throw `UnsupportedError`.

The RED evidence for the behavior rows lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `WalletMockData.single()` returns a value for a `ZfaMoney` field (no `UnsupportedError`) | `zorphy/test/emission/issue_1262_foreign_archetype_mock_seed_test.dart` (`a foreign archetype field seeds through its MockData`) | DONE |
| 2 | The seed goes through `ZfaMoneyMockData`, not a hardcoded literal | same test — the composed part contains `ZfaMoneyMockData.single(` and the program prints the MockData's `balance=1003` | DONE |
| 3 | Existing zorphy mock-fixture tests stay green | mock/seed/composer/shared-part slice in `tdd/cycle-log.md` | DONE |

## Resolver rows (the fail-closed rules)

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 4 | A type with a `<Name>MockData` but no Zorphy archetype contract is NOT registered | `zorphy/test/emission/issue_1262_foreign_archetype_mock_seed_test.dart` (`Plain`/`PlainMockData` negative in every runtime test) | DONE |
| 5 | A hidden `$<Name>` contract still seeds when its MockData is visible | `zorphy/test/emission/issue_1262_foreign_archetype_mock_seed_test.dart` (`a hidden contract still seeds when its MockData is visible`) | DONE |
| 6 | An archetype of this run is not registered as foreign | `zorphy/test/emission/issue_1262_foreign_archetype_mock_seed_test.dart` (`an archetype of this run is not registered as foreign`) | DONE |

## Not in this PR (named, not silently dropped)

- **Prefixed type spellings (`core.ZfaMoney`).** The seeder classifies by bare
  type text, so a prefixed import remains unseedable exactly as before; the
  issue's reproduction uses an unprefixed import.
- **A consumer seed registry for non-archetype foreign types.** The issue
  names it as a possible follow-up for types that are not Zorphy archetypes;
  the acceptance criteria only require the archetype case.
