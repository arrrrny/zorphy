# TDD Test List — 1023: a nullable enum sample is a non-null member, never `Enum?.value`

Feature: `SampleValueAstBuilder._enumPair` built its member access on the field's
raw `dartTypeSource`, so a nullable enum field (`NetworkFailureReason?`) produced
`NetworkFailureReason?.tls`. Under the contract emitter's `useNullSafetySyntax:
true` configuration that renders as a **null-aware access on the type literal**,
which the analyzer rejects as `invalid_null_aware_operator` — the consumer's
generated contract test did not compile. The sample is a non-null member, so the
`?` must not reach the type reference.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A nullable enum field samples `NetworkFailureReason.tls` / `.dns` — the rendered source never contains `?.` | `zorphy/test/contract_test/sample_value_ast_builder_test.dart` (`a nullable enum samples plain members, never a null-aware access`) | DONE |
| 2 | The nullable `copyWith` sample is the same non-null member (`nullableSample`) | `zorphy/test/contract_test/sample_value_ast_builder_test.dart` (`the nullable copyWith sample is the non-null member`) | DONE |
| 3 | A non-nullable enum field samples its members unchanged (no regression from the `_nonNullable` normalisation) | `zorphy/test/contract_test/sample_value_ast_builder_test.dart` (`a non-nullable enum samples its members unchanged`) | DONE |
| 4 | A nullable enum **collection element** samples a plain member (`<NetworkFailureReason?>[NetworkFailureReason.tls]`), never `?.` | `zorphy/test/contract_test/sample_value_ast_builder_test.dart` (`a nullable enum collection element samples a plain member`) | DONE |
| 5 | The samples are asserted through the contract emitter's own configuration (`DartEmitter.scoped(useNullSafetySyntax: true)`), because a bare `DartEmitter()` renders the plain `.property` and passes on the unfixed tree | `zorphy/test/contract_test/sample_value_ast_builder_test.dart` (`_source` helper, used by every case above) | DONE |

## Not covered by a test, and why

- The end-to-end `ZorphyContractTestBuilder` run over a real archetype is
  recorded in `tdd/cycle-log.md` as the consumer-symptom reproducer
  (`final updated0 = baseline.copyWith(mode: MultiMode?.beta);`). It is evidence
  for the RED step, not a gate: the builder needs `build_test`, which the
  package's unit surface does not spawn.
- `_isObjectLike` and the `dartTypeSource` normalisation it shares are exercised
  through the same rows (both call the new `_nonNullable` seam); a separate
  assertion for `Object?` would assert the helper twice.
