# TDD Cycle Log — Issue #1272 (imported `@ZorphyValue`/`@ZorphyUnion` intent fields)

Append-only evidence for the
`zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart`
change carried by `fix/issue-1272` (with the wire-metadata recovery in
`node_reader_fields.dart` and the `splitTypeArguments` reuse in
`hierarchy_resolver.dart`). Companion tests: the new
`zorphy/test/generation/issue_1272_imported_intent_fields_test.dart` (two-library
compose + RUN: strict round trip, deterministic digest, foreign package) and the
mirrored pair `zorphy/test/parser/hierarchy_resolver_test.dart` (resolver
verdicts).

The defect: `_intentEncodability` refused every `@ZorphyValue` declared outside
the intent's own library (`if (!isLocal) return (encodable: false, entity: false);`)
and accepted `dynamic`, which `canonical_json.dart` rejects (#1024). A generated
value carries its own `toWire`/`fromWire` wherever it is declared, so the
locality refusal had no wire reason; the only real gap was classification,
closed by recording the imported contract in `wireElementTypes`.

---

## Cycle 1 — RED: imported value/union fields are refused, dynamic accepted

**Test-first step.** The new generation test and the resolver-pair group were
written before the fix; the generation test resolves two real libraries,
composes each part and runs the program.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/generation/issue_1272_imported_intent_fields_test.dart`
  → `+0 -3: Some tests failed.`
  - cross-library: `Expected: empty` / `Actual: MappedListIterable<ZorphyDiagnostic, String>:[` `'ZORPHY_E004',` ×5 `]`
  - foreign package: the same five `ZORPHY_E004` diagnostics
  - dynamic: `Expected: contains 'ZORPHY_E004'` / `Actual: []` / `Which: does not contain 'ZORPHY_E004'`

**GREEN step.** `_intentEncodability` now judges a value/union payload by its
own fields regardless of declaring library (cycle-guarded), recovers an
unreadable generated class's SPEC from the library scope, and rejects `dynamic`
at every position exactly as `canonical_json.dart` does; `_unresolvedWireTypes`
records an imported value/union contract in the field's wire metadata so the
boundary codec classifies it as a nested node.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/generation/issue_1272_imported_intent_fields_test.dart test/parser/hierarchy_resolver_test.dart test/canonical_json_test.dart test/generation/polymorphic_intent_digest_test.dart test/generation/intent_wire_boundary_test.dart test/validator_test.dart test/validator/archetype_validator_test.dart test/emission/intent_emitter_test.dart`
  → `+123: All tests passed!`
- after the generic-payload fail-closed guard was added to the same group:
  `cd zorphy && dart test -j 1 <the same eight files>`
  → `+124: All tests passed!`
