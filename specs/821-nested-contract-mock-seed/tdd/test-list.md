---
feature: 821-nested-contract-mock-seed
branch: fix/issue-821
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 78a4129a
updated_at: 78a4129a
suite_baseline: green
---
# Test List — 821: a nested `$`-declared contract field seeds by recursion

Behaviour under change: `<Name>MockData.single({int seed})` produces a value for
a field typed as another `$`-declared contract by recursing into that
contract's own `<Clean>MockData.single(seed:)`, so the value stays a pure
function of the caller's seed. `<Name>WireFixtures.validMap()` /
`corruptMaps()` inherit it, being built on `single(seed:)`.

## Acceptance behaviours

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `single(seed:)` of an aggregate with a `$`-typed field returns a value instead of throwing `UnsupportedError`, and the nested value is seeded from the nested contract's own seeder with the SAME seed | issue "Expected" | e2e (compose + run) | DONE | `zorphy/test/emission/issue_821_nested_contract_mock_seed_test.dart` |
| A2 | `<Name>WireFixtures.validMap()` / `corruptMaps()` carry the nested contract (nested map) instead of throwing | issue "Expected" | e2e (compose + run) | DONE | same file |
| A3 | `list(count: n)` seeds element `i` with `i`, so the nested value follows the outer seed | issue "Expected" (`list()`) | e2e (compose + run) | DONE | same file |

## Driven by the change, not by the issue body

| behavior | test |
|----------|------|
| The wire-capability matrix's `nested entity` seed cell becomes `Enforced`, and the seed program proves it executably | `zorphy/test/release/wire_capability_matrix_test.dart` (`mock seeder honors the matrix`) |
| The seed classifier's declared kind set now includes `nestedEntity` | `zorphy/test/runtime/wire_kind_evaluated_test.dart` (`seed classifier set preserves its exact members`) |
| A field type that is STILL outside the surface (`Uri`) is omitted when nullable and blocks the node when required | `zorphy/test/golden/mock_data_compile_test.dart`, `zorphy/test/golden/mock_data_golden_test.dart` |

## RED evidence

`tdd/cycle-log.md`: the issue's verbatim reproducer failing through the real
pipeline (`dart run` exit 255, `has no seedable value: sellerKey is $SellerKey`),
the new case failing on `Expected: <0> Actual: <255>` with the same message, and
the two contract updates' pre-update failures measured by running them against
the fixed emitter.

## Out of scope

- `samplePatch()` for a `$`-typed field. Its fluent builder carries a
  `PatchNested` rather than a raw value, which is a patch-surface question
  (matrix `nested entity` patch cell), not this seeder's — the issue names
  `samplePatch()` as the surface that already worked.
- Sweeping `lib/src/emitters/mock_fixture_emitter.dart` into the mutation
  manifest. It is declared in `mutation-sweep-backlog.txt` (220 measured
  mutants, #822); the ratchet walks the backlog down, exactly as it did not
  promote the file for the #561 mock-seeder fix.
