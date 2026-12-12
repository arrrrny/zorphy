# Cycle Log — 1023: a nullable enum sample is a non-null member, never `Enum?.value`

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-12. Issue: arrrrny/zorphy#1023.

---

## Cycle 1 — a nullable enum field samples `Reason.tls`, not `Reason?.tls` (U1)

**Test-first step.** Wrote the cases in the paired test
`zorphy/test/contract_test/sample_value_ast_builder_test.dart` BEFORE any
production change, rendering the sample with the SAME emitter configuration the
contract emitter uses (`DartEmitter.scoped(orderDirectives: true,
useNullSafetySyntax: true)`). The first draft rendered with a bare
`DartEmitter()` and PASSED on the unfixed tree: `property(...)` itself is plain;
the `?.` is produced only under null-safety syntax emission. The reproducer is
the emitter configuration, not the AST shape alone.

An end-to-end `build_test` run of `ZorphyContractTestBuilder` over an archetype
with `MultiMode? get mode;` confirmed the consumer's symptom on the unfixed
tree:

```dart
final updated0 = baseline.copyWith(mode: MultiMode?.beta);
expect(updated0.mode, equals(MultiMode?.beta));
```

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/contract_test/sample_value_ast_builder_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `Expected: 'NetworkFailureReason.tls'`
  - `Actual: 'NetworkFailureReason?.tls'`
  - `test/contract_test/sample_value_ast_builder_test.dart 31:7  main.<fn>.<fn>`

**GREEN step.** `zorphy/lib/src/contract_test/sample_value_ast_builder.dart`:
`_enumPair` now strips a trailing `?` from `dartTypeSource` before `_referType`
(the same treatment `nullableSample` already applied), so the member access is
built on a non-nullable type reference.

**GREEN evidence (same command):**

- `cd zorphy && dart test -j 2 test/contract_test/sample_value_ast_builder_test.dart`
  → `00:00 +2: All tests passed!`

**Slice runs (full suite deferred to the merge gate):**

- `dart test -j 2 test/contract_test`
  → `00:09 +36: All tests passed!`
- `dart analyze lib/src/contract_test/sample_value_ast_builder.dart test/contract_test/sample_value_ast_builder_test.dart`
  → `No issues found!`
- `dart format --set-exit-if-changed lib/src/contract_test/sample_value_ast_builder.dart test/contract_test/sample_value_ast_builder_test.dart`
  → `Formatted 2 files (0 changed)`
