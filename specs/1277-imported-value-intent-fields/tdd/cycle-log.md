# TDD Cycle Log — 1277: an imported @ZorphyValue is a valid @ZorphyIntent field

Scope:
- `zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart` (the
  intent payload encodability verdict).
- `zorphy/lib/src/parser/hierarchy_resolver/node_reader_types.dart` (the wire
  element classification and the spec/generated-class resolution).
- Paired tests: `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`,
  `zorphy/test/parser/hierarchy_resolver/node_reader_types_test.dart`.
- End-to-end: `zorphy/test/generation/intent_wire_boundary_test.dart`.

An `@ZorphyIntent` field typed as a `@ZorphyValue` from ANOTHER package was
refused with `ZORPHY_E004` even though the value's generated class carries
`toWire`/`fromWire`: `_intentEncodability` only accepted a value declared in
the current library, and the `$` spec spelling never recorded its generated
class in `wireElementTypes`. The fix resolves the `$` spec / generated-class
pair through the analyzer's library and accepts an imported value when the
generated class declares the Zorphy wire contract (static `fromWire` returning
`ZorphyBoundaryResult<…>`); the boundary codec then classifies the field as a
nested node by its clean name and calls the value's own codec.

## Cycle 1 — RED: an imported value with a full wire contract is refused

`resolver_type_helpers_test.dart` resolves two libraries: a contract package
declaring `$ImportedData` plus its generated `ImportedData` (with `toWire` and
a `fromWire` returning `ZorphyBoundaryResult`), and an intent library importing
it. Both the generated-class spelling (`ImportedData`, the issue's
reproduction) and the `$` spec spelling (`$ImportedData`) must be accepted; a
value with no wire surface must stay refused. `node_reader_types_test.dart`
asserts the `$` spec spelling records `ImportedData` in `wireElementTypes`.

**RED evidence (commands run, output excerpted):**

- `dart test -j 2 test/parser/hierarchy_resolver/resolver_type_helpers_test.dart test/parser/hierarchy_resolver/node_reader_types_test.dart` → `+12 -3: Some tests failed.`

```
+5 -1: test/parser/hierarchy_resolver/resolver_type_helpers_test.dart: an imported @ZorphyValue named by its generated class is a command payload [E]
  Expected: empty
    Actual: WhereIterable<ZorphyDiagnostic>:[
              ZorphyDiagnostic:ZORPHY_E004: $ScrapePageIntent — intent field "target" has type "ImportedData" with no canonical command wire envelope.
              --> fix: replace `ImportedData` with a `@ZorphyValue` command payload.
            ]

+6 -2: test/parser/hierarchy_resolver/resolver_type_helpers_test.dart: an imported @ZorphyValue named by its $ spec is a command payload [E]
  Expected: empty
    Actual: WhereIterable<ZorphyDiagnostic>:[
              ZorphyDiagnostic:ZORPHY_E004: $ScrapePageIntent — intent field "target" has type "ImportedData" with no canonical command wire envelope.
            ]

+12 -3: test/parser/hierarchy_resolver/node_reader_types_test.dart: a $ spec records its generated wire class by clean name [E]
  Expected: Set:['Imported']
    Actual: Set:[]
     Which: does not contain 'Imported'
12 -3: Some tests failed.
```

The end-to-end test was also run against the unfixed lib sources (stashed,
then restored):

- `dart test -j 2 test/generation/intent_wire_boundary_test.dart -n 'imported @ZorphyValue round-trips'` → `+0 -1: Some tests failed.`

```
+0 -1: #600 — ZorphyPatch/@ZorphyValue command payloads an imported @ZorphyValue round-trips as an intent field [E]
  Expected: empty
    Actual: MappedListIterable<ZorphyDiagnostic, String>:['ZORPHY_E004', 'ZORPHY_E004']
  the imported value carries a generated wire contract
+0 -1: Some tests failed.
```

## Cycle 2 — GREEN: the imported pair is resolved and classified

`_valueWirePair` resolves the annotated spec (either spelling) and the class
that carries its wire contract in the same library; `_intentEncodability`
accepts an imported value only when that pair exists (a local value keeps its
old `knownNodes` path, unchanged), and `_wireElementTypes` records the
generated class's clean name so the boundary codec takes its `_Shape.node`
branch. The value's own fields are still validated recursively with the cycle
guard, so a value carrying a `Duration`/`Set`/unwireable field stays refused.

- `dart test -j 2 test/parser/hierarchy_resolver/resolver_type_helpers_test.dart test/parser/hierarchy_resolver/node_reader_types_test.dart` → `+15: All tests passed!`
- `dart test -j 2 test/generation/intent_wire_boundary_test.dart` → `+12: All tests passed!` (the intent round-trips, its digest is stable, the wire map survives `jsonEncode`, and a corrupt nested map reports `/target/host`)
- `dart test -j 2 test/generation` → `+91: All tests passed!`
- `dart test -j 2 test/parser/hierarchy_resolver test/parser/hierarchy_resolver_test.dart test/parser/hierarchy_resolver_interfaces_test.dart test/runtime/hierarchy_resolver_evaluated_test.dart` → `+135 -1` on a 30s timeout in an unrelated `@ZorphyRedacted` test; that file re-run alone → `+11: All tests passed!` (host-load flake)
- `dart analyze <the five touched files>` → `No issues found!`
