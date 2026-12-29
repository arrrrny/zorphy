# TDD Cycle Log — #1453 diagnostic code collisions + the PR #1475 review fixes

Scope: the CodeRabbit findings on PR #1475 that were newer than the previous
fixes round — `zorphy/lib/validator.dart` (entity-root principalKey, composite
nullability, constant-reference deferral, inferred-vs-missing members),
`zorphy/lib/src/canonical_json.dart` (reject `Iterable`), the `ZORPHY_W007` /
`ZORPHY_W009` warning codes in the registry + the two CLI emitters, and the
suite corrections (`checks_pubspec_test.dart` helper, the indexes spelling +
undeclared-symbol control, `project_validator_test_suite.dart` :172/:632),
`test-pairing-baseline.txt`, and `zorphy/api.txt`.

## Behaviors added / changed

- A `@ZorphyEntity` subtype (extends/implements a parent) no longer gets a
  false E001 — the required `principalKey` check applies to entity ROOTS only
  (resolver parity, `resolve_phases.dart:97`).
- A COMPOSITE `principalKey` may have nullable components; a SCALAR key stays
  non-nullable (resolver parity, `resolve_phases.dart:130-140`).
- Constant-reference components (`const k = #id; principalKey: k`) and inferred
  member types are deferred to the resolver instead of being reported invalid
  / "names no field".
- `hasCanonicalJsonForm` rejects `Iterable` (keeping `List<DateTime>`), matching
  the resolver.
- The two legacy CLI warnings (untyped composite-key base, generic entity) get
  their own `ZORPHY_W007` / `ZORPHY_W009` registry codes instead of reusing the
  E007/E009 error codes.

**RED evidence** — run against the unfixed lib (the five `lib/` fix files
stashed, so the new tests run against the pre-fix source).

Result: `→ +48 -7` — Some tests failed.

Command (in the task clone, with the five `lib/` fix files stashed so the new
tests run against the pre-fix source):

```
dart test -j 2 test/validator_test.dart test/canonical_json_test.dart \
  test/runtime/polymorphic_ir_evaluated_test.dart
```

Failing (RED) on the unfixed source:

```
test/canonical_json_test.dart: hasCanonicalJsonForm (L36) a parametrized container matches on its base name, not its full text [E]
test/canonical_json_test.dart: hasCanonicalJsonForm (L36) Iterable is rejected while List<DateTime> is allowed (finding on #1453) [E]
test/validator_test.dart: principalKey root/subtype parity and deferral (finding on #1453) a subtype that implements a root does not report E001 (finding on #1453) [E]
test/validator_test.dart: principalKey root/subtype parity and deferral (finding on #1453) a composite principalKey with a nullable component is clean (finding on #1453) [E]
test/validator_test.dart: principalKey root/subtype parity and deferral (finding on #1453) a constant-reference principalKey defers to the resolver (finding on #1453) [E]
test/validator_test.dart: principalKey root/subtype parity and deferral (finding on #1453) an inferred-typed principalKey member defers (finding on #1453) [E]
test/runtime/polymorphic_ir_evaluated_test.dart: loading ... [E]   # the W-codes are not in the unfixed registry
```

Example concrete output:

```
Iterable is rejected while List<DateTime> is allowed (finding on #1453)
  Expected: false
   Actual:   <true>
```

## GREEN (after the fixes are applied)

Same command with the fixes restored:

```
All tests passed!   # validator parity (incl. the 4 new cases + the scalar
                    # nullable parity guard), canonical_json Iterable, and the
                    # W-code/emission + enum-order tests
```

The wider affected suite (`validator_test`, `canonical_json_test`,
`polymorphic_ir_evaluated_test`, both `project_validator_test` entry points,
`checks_pubspec_test`, `checks_indexes_helpers_test`, `validator_parity_test`)
is green: 291 passed, 0 failed.