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

---

## Cycle 2 — RED: the #1287 review findings (top type, trimming, prefix, inherited payload, generic union)

**Test-first step.** Each fix got its assertion first and was run against the
unfixed head:

- `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` (the
  mirrored pair) gained: the top-type/map-argument agreement, raw collections,
  a prefix-only payload's written spelling, inherited payload fields, and a
  generic union root.
- `zorphy/test/parser/declared_type_text_test.dart` is the new mirrored pair for
  `lib/src/parser/declared_type_text.dart` (its baseline entry is removed).
- `zorphy/test/generation/issue_1272_imported_intent_fields_test.dart` gained a
  prefix-only foreign-import round trip.

**RED evidence** (commands run, output excerpted):

- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolver_type_helpers_test.dart test/parser/declared_type_text_test.dart`
  → `+4 -6: Some tests failed.`
  - top type: `Expected: {'plain': false, 'maybe': false, 'nothing': false, 'list': true, 'map': true}` / `Actual: {'plain': true, 'maybe': true, 'nothing': true, 'list': true, 'map': false}`
  - prefix: `Expected: 'p.CommandData'` / `Actual: 'CommandData'`
  - inherited payload: `Expected: contains 'ZORPHY_E004'` / `Actual: []`
  - generic union: `Expected: contains 'ZORPHY_E004'` / `Actual: []`
  - declared type text: `Expected: 'p.CommandData?'` / `Actual: 'CommandData?'`
- `cd zorphy && dart test -j 1 test/generation/issue_1272_imported_intent_fields_test.dart --plain-name 'a PREFIX-ONLY foreign import round-trips strict'`
  → the generated part named the unprefixed type:
  `intents.zorphy.dart:536:58: Error: 'CommandData' isn't a type.`

**GREEN step.** `declaredTypeText` recovers the source text when the display
spelling is not visible unprefixed; `_intentEncodability` takes a `topLevel`
flag and rejects `Null` everywhere; `_typeArguments` trims each written
argument; the wire/enum/interface readers pair the resolved tree with the
written text; `_payloadEncodability` judges the nearest-first payload surface
(ancestors included) and a generic union root is rejected before its variants.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolver_type_helpers_test.dart test/parser/declared_type_text_test.dart`
  → `+10: All tests passed!`
- `cd zorphy && dart test -j 1 test/generation/issue_1272_imported_intent_fields_test.dart`
  → `+4: All tests passed!` (includes both foreign round trips, prefixed and unprefixed)
- `cd zorphy && dart analyze --fatal-infos lib/src/parser/declared_type_text.dart lib/src/parser/hierarchy_resolver`
  → `No issues found!`
