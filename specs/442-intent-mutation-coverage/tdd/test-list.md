# TDD Test List — 442: intent.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/intent.dart` as the third all-file
mutation target and kill every generated mutant without changing production
behavior.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Canonical JSON emits exact scalar forms for null, booleans, ints, doubles, strings, and signed zero | `zorphy/test/runtime/intent_digest_evaluated_test.dart` | DONE |
| 2 | Canonical JSON sorts map keys recursively and preserves list order | `zorphy/test/runtime/intent_digest_evaluated_test.dart` | DONE |
| 3 | Canonical JSON rejects non-finite numbers, non-string keys, and unsupported values with exact messages | `zorphy/test/runtime/intent_digest_evaluated_test.dart` | DONE |
| 4 | Digest matches a known SHA-256 vector and remains stable across map order | `zorphy/test/runtime/intent_digest_evaluated_test.dart` | DONE |
| 5 | Digest separates intent names, fields, list order, scalar types, and null presence | `zorphy/test/runtime/intent_digest_evaluated_test.dart` | DONE |
| 6 | Mutation sweep reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/intent-mutation.xml` | DONE |
| 7 | Runtime suite and aggregate mutation gate remain green | `zorphy/test/runtime/` + `scripts/mutation_gate.sh` | PENDING |
