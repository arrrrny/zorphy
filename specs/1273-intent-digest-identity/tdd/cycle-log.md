# TDD Cycle Log — 1273: identity-field scoping / digest exclusion on `@ZorphyIntent`

Issue: arrrrny/zorphy#1273.

The durable identity of a replayed intent (`intentDigest()`) must be able to
differ from its crash-recovery payload (`toWire()`/`fromWire()`). Three cycles:
the annotation surface, the resolver/IR + diagnostics, and the emitter's digest
map proven at runtime.

---

## Cycle 1 — the annotation surface

`zorphy_annotation/lib/src/zorphy_field.dart` gains
`bool includeInDigest = true` (copied by `asObject`); `archetypes.dart` gains
`List<Symbol>? identity` on `@ZorphyIntent`.

**RED evidence.** Against the unfixed tree:

- `cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart test/archetypes_test.dart`
  → `+0 -2: Some tests failed.`

```
test/archetypes_test.dart:43:9: Error: No named parameter with the name 'identity'.
          identity: [#target, #refreshKey],
          ^^^^^^^^
test/archetypes_test.dart:40:51: Error: The getter 'identity' isn't defined for the type 'ZorphyIntent'.
        expect(const ZorphyIntent(replaySafe: true).identity, isNull);
                                                    ^^^^^^^^
+0 -2: Some tests failed.
Failing tests:
  test/archetypes_test.dart: loading test/archetypes_test.dart
  test/zorphy_field_test.dart: loading test/zorphy_field_test.dart
```

**GREEN step.** After the annotations landed:

- `cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart test/archetypes_test.dart`
  → `+61: All tests passed!`

---

## Cycle 2 + 3 — the parser/IR and the digest emitter

`ZorphyFieldIr.includeInDigest` and `ZorphyNodeIr.identityFields` carry the
declarations; the resolver inherits identity down the hierarchy and reports
`ZORPHY_E009` (invalid/ignored/contradictory identity entry) and
`ZORPHY_E010` (redacted secret in the digest); `_digestEntries` filters through
the shared `ZorphyNodeIr.digests` while `_payloadEntries` (the wire) stays
unfiltered.

**RED evidence.** Against the unfixed emitter:

- `cd zorphy && dart test -j 2 --timeout 120s test/emission/intent_emitter/payload_helpers_test.dart`
  → `+3 -2: Some tests failed.`

```
#1273 — digest scoping keeps the wire complete includeInDigest: false drops the field from the digest only [E]
  Expected: not contains '\'requestSlots\':'
  Actual: 'String intentDigest() => ZorphyIntentDigest.compute(intentName, { \'target\': this.target, \'requestSlots\': this.requestSlots, '
  an excluded field must not enter the identity digest
#1273 — digest scoping keeps the wire complete identity narrows the digest to the listed fields [E]
  Expected: not contains '\'requestSlots\':'
  Actual: 'String intentDigest() => ZorphyIntentDigest.compute(intentName, { \'target\': this.target, \'refreshKey\': this.refreshKey, \'requestSlots\': this.requestSlots, '
  identity is an allowlist over the payload
+3 -2: Some tests failed.
```

- `cd zorphy && dart test -j 2 --timeout 120s test/generation/polymorphic_intent_digest_test.dart --name '#1273'`
  → `+1 -4: Some tests failed.`

```
#1273 — digest scoping identity fields hash, excluded fields still round-trip [E]
  Which: does not contain 'same=true'
  a field outside the identity must not change the digest
#1273 — digest scoping an invalid identity symbol is a ZORPHY_E009 diagnostic [E]
  Expected: true
  Actual: <false>
#1273 — digest scoping an ignored identity field is a ZORPHY_E009 diagnostic [E]
  Expected: true
  Actual: <false>
#1273 — digest scoping a redacted field in the digest is a ZORPHY_E010 diagnostic [E]
  Expected: true
  Actual: <false>
+1 -4: Some tests failed.
```

**GREEN step.** The same commands after the emitter/resolver landed:

- `cd zorphy && dart test -j 2 --timeout 120s test/emission/intent_emitter/payload_helpers_test.dart`
  → `+5: All tests passed!`
- `cd zorphy && dart test -j 2 --timeout 120s test/generation/polymorphic_intent_digest_test.dart --name '#1273'`
  → `+5: All tests passed!`
- `cd zorphy && dart analyze --fatal-infos lib test/emission/intent_emitter/payload_helpers_test.dart test/generation/polymorphic_intent_digest_test.dart`
  → `No issues found!`
