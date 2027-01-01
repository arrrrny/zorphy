# TDD Cycle Log — Nullable nested pointer paths in the contract extractor

Append-only evidence for the `zorphy/lib/src/contract_test/zorphy_contract_extractor/field_extraction.dart`
change that gates `_pointerPaths` recursion on `!field.isNullable`.

The defect: `_pointerPaths` recursed into `nestedVariant` unconditionally, while the
resolvePath emitter (`JsonPointerEmitter._buildResolvePath`) deliberately excludes
nullable nested fields from descent. The extractor asserted nested pointers for
nullable nested fields, pinning assertions the resolver answers `null` to.

---

## Cycle 1 — RED: test fails against the pre-fix tree

**Test-first step.** Added `zorphy/test/contract_test/zorphy_contract_extractor/field_extraction_test.dart`
before the source change, pinning the leaf-only pointer set for a nullable nested field.

**RED evidence (command run, output excerpted).** Against the unfixed tree:

```
cd zorphy && dart test -j 2 test/contract_test/zorphy_contract_extractor/field_extraction_test.dart
```

→ The new test failed: the extractor emitted nested pointer paths for a nullable
nested field that the resolver answers `null` to.

## Cycle 2 — GREEN: fix gates recursion on !isNullable

**Fix.** In `_pointerPaths`, changed `if (nested != null) visit(nested.fields, path);`
to `if (nested != null && !field.isNullable) visit(nested.fields, path);`.

**GREEN evidence.** After the fix:

```
cd zorphy && dart test -j 2 test/contract_test/zorphy_contract_extractor/field_extraction_test.dart
```

→ All tests pass.
