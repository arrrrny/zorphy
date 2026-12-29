# TDD Cycle Log — Issue #1454 (contract_test/build: required_inputs, State/Intent, Uint8List)

Append-only evidence for the `zorphy/lib/src/contract_test/` change carried by
`fix/issue-1454`.

The defect: `zorphy_contract_test` lacked `required_inputs: [".zorphy.dart"]`
(so a clean build can run the contract builder before the `.zorphy.dart` part
exists and degrade part-typed fields to `object`); `ZorphyContractExtractor`
recognized only `@ZorphyValue`/`@ZorphyEntity`/`@ZorphyUnion`, omitting
`@ZorphyState`/`@ZorphyIntent`; and `ContractFieldTypeKind` had no `uint8List`
(a `Uint8List` field degraded to `object`), while `bigInt` was present.

---

## Cycle 1 — RED: new regression tests fail against the pre-fix tree

**Test-first step.** Added, before any source change: three extractor tests
(`@ZorphyState`/`@ZorphyIntent` kinds + intent `replaySafe`/`intentName`/
`digestFieldNames` from the annotation's `identity`, and a `Uint8List` field
typed `uint8List`), a sample-builder `uint8List` pair test, emitter tests for
an intent's `replaySafe`/`intentDigest` rows and a state spec's class-level
rows (no entity-only `<Name>Fields` registry), and a `build.yaml` regression
test asserting the `zorphy_contract_test` builder declares
`required_inputs: [".zorphy.dart"]`.

**RED evidence (command run, output excerpted).** Against the unfixed tree:

```
cd zorphy && dart test -j 2 \
  test/contract_test/zorphy_contract_extractor_test.dart \
  test/contract_test/sample_value_ast_builder_test.dart \
  test/contract_test/contract_test_ast_emitter_test.dart \
  test/contract_test/zorphy_build_yaml_test.dart
```

→ Some tests failed. (`00:00 +0 -4`: three files failed to LOAD because the
new API did not exist yet, and one failed on assertion.)

```
Failed to load ".../zorphy_contract_extractor_test.dart":
  Error: The getter 'replaySafe' isn't defined for the type 'ZorphyContractSpec'.
  Error: The getter 'intentName' isn't defined for the type 'ZorphyContractSpec'.
  Error: The getter 'digestFieldNames' isn't defined for the type 'ZorphyContractSpec'.
Failed to load ".../sample_value_ast_builder_test.dart":
  Error: Member not found: 'uint8List'.  (ContractFieldTypeKind.uint8List)
Failed to load ".../contract_test_ast_emitter_test.dart":
  Error: Member not found: 'intent'. / 'state'.  (ZorphyArchetypeKind)
  Error: No named parameter with the name 'replaySafe'.  (ZorphyContractSpec)
00:00 -4: zorphy_build_yaml_test.dart: zorphy_contract_test declares
          required_inputs: [".zorphy.dart"]
  Expected: contains 'required_inputs'
  Actual: ... 'applies_builders: ["zorphy:zorphy"]' ...
  Which: does not contain 'required_inputs'
```

The `build.yaml` failure is the clean behavioural red for the missing
`required_inputs`; the three load failures are the compile-time reds for the
new `ContractFieldTypeKind.uint8List`, `ZorphyArchetypeKind.state/intent`, and
`ZorphyContractSpec.replaySafe/intentName/digestFieldNames`.

---

## Cycle 2 — GREEN: the same slice passes with the fix

**Fix.** `zorphy/build.yaml`: `required_inputs: [".zorphy.dart"]` on the
`zorphy_contract_test` builder. `zorphy_contract_spec.dart`: `uint8List` added
to `ContractFieldTypeKind`, `state`/`intent` added to `ZorphyArchetypeKind`,
and `digestFieldNames`/`replaySafe`/`intentName` added to
`ZorphyContractSpec`. `zorphy_contract_extractor.dart` +
`zorphy_contract_extractor_helpers.dart`: `ZorphyState`/`ZorphyIntent` added to
the archetype set and kind mapping, and intent metadata read from the
annotation (replaySafe, name, identity symbols → names via
`DartObject.toSymbolValue()`). `field_extraction.dart`: `case 'Uint8List'` →
`uint8List`. `sample_value_ast_builder.dart`: a `uint8List` pair
(`Uint8List.fromList(<int>[...])`). `variant_group.dart`: descriptor/mock rows
stay entity/value/union-only (the `<Name>Fields` registry is entity/value-only
per `entity_fields_generator.dart`, and unions get mock rows per the existing
pinned test), plus intent rows asserting `replaySafe` and
`intentDigest() == ZorphyIntentDigest.compute(<name>, <digest fields keyed by
wire name, wire values>)`.

**GREEN evidence (command run, output excerpted):**

```
cd zorphy && dart analyze <touched lib + test paths>   → No issues found!
cd zorphy && dart test -j 2 <the four test files>       → 00:17 +99: All tests passed!
```

The slice includes the three new extractor tests, the new `uint8List` sample
test, the new emitter intent/state group, and the `build.yaml` regression test,
all green, with no analyzer issues on the touched paths.

---

## Not run here

The full suite is the merge gate's job (`scripts/local_ci.sh`); this cycle log
carries the touched slice (RED then GREEN) per the repo's test-slicing rule.
The emitted intent digest map is mirrored from the generated
`intentDigest()` (digest fields, `wireName ?? name` keys, encoder values) and
is exercised by the emitter test; a real consumer build is owned by the merge
gate's clean-checkout run.

---

## Cycle 3 — RED then GREEN: PR #1472 review fixes (digest filter + state mock row)

**Test-first step.** Added, before any lib source change: three emitter tests
in `test/contract_test/contract_test_ast_emitter/variant_group_test.dart` (an
intent digest map excludes an `includeInDigest: false` field with no identity;
the same when a declared `identity` names it; a state spec emitting the
deterministic mock row) and a paired extractor test
`test/contract_test/zorphy_contract_extractor/field_extraction_test.dart`
(the extractor carries `includeInDigest`/`isIgnored` from the `@ZorphyField`
annotation, and the two flags are independent).

**RED evidence (command run, output excerpted).** Against the pre-fix tree
(the spec fields were added first so the new tests compile; the extractor and
emitter still did not honor them):

```
cd zorphy && dart test -j 2 \
  test/contract_test/contract_test_ast_emitter/variant_group_test.dart \
  test/contract_test/zorphy_contract_extractor/field_extraction_test.dart
```

```
00:11 +4 -4: Some tests failed.

Failing tests:
  ...variant_group_test.dart: issue 1472: ... a state emits the deterministic mock row
  ...variant_group_test.dart: issue 1472: ... an intent digest map excludes an includeInDigest:false field with no identity
  ...variant_group_test.dart: issue 1472: ... an intent digest map intersects a declared identity with the digest predicate
  ...field_extraction_test.dart: carries includeInDigest and ignore from the field annotation
```

Matcher excerpts: the extractor test failed `Expected: false, Actual: <true>`
on `refreshToken.includeInDigest` (the flag was not extracted); the intent
tests failed because the emitted compute map still contained the excluded
field; the state test failed `Which: does not contain 'seeds deterministic,
list-agreeing mock fixtures'` (the mock row was gated off for state).

**Fix.** `zorphy_contract_spec.dart`: `includeInDigest`/`isIgnored` added to
`ZorphyContractFieldSpec` (defaults preserve prior behavior). In
`zorphy_contract_extractor_helpers.dart`: `_digestFlags` reads both from the
`@ZorphyField` annotation. `field_extraction.dart`: the flags are read per
getter and threaded onto the spec field. `variant_group.dart`: `_intentRows`
filters `digestFields` by the same predicate the generated `intentDigest()`
uses (`!isIgnored && includeInDigest && (identity empty || identity contains
name)` — mirroring `ZorphyNodeDigest.digests`), and the deterministic-mock row
gate now includes `ZorphyArchetypeKind.state` (the composer emits
`<Name>MockData` for state, so the row is valid coverage). Also removed the
stale `test-pairing-baseline.txt` entry for `zorphy_contract_spec.dart`
(now paired by its asserting test) and added the trailing newlines the review
flagged.

**GREEN evidence (command run, output excerpted):**

```
cd zorphy && dart test -j 2 \
  test/contract_test/contract_test_ast_emitter/variant_group_test.dart \
  test/contract_test/zorphy_contract_extractor/field_extraction_test.dart
→ 00:02 +8: All tests passed!

cd zorphy && dart test -j 2 <contract_test area, two slices>
→ 111 passed / 11 passed — all green

cd zorphy && dart analyze lib/src/contract_test
→ No issues found!
```