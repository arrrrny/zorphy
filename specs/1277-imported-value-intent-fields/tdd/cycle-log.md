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

---

## Cycle 3 — review fix: acceptance must not depend on a same-phase part

Review finding on #1282 (functional correctness): `_valueWirePair` resolved
the wire class by walking `spec.library.classes`, so an imported
`@ZorphyValue` was accepted only while its generated class was
analyzer-visible. But the `.zorphy.dart` part is a same-phase output of the
very builder resolving the importing library (`isReadableId` refuses it) —
exactly the shape #1257 measured for an imported union root. The tests
hand-wrote `ImportedData` beside `$ImportedData`, so they could not catch it.

The fix mirrors #1257: when the `$` spec is a non-generic `@ZorphyValue` and
NO class with its clean name is readable at all, the spec alone is accepted
(its fields are still validated recursively by `_encodableValueFields`), and
`wireElementTypes` records the clean name the emitted part will declare. A
READABLE class that declares no wire contract keeps the fail-closed refusal.

**RED evidence** (the two lib files stashed, the new tests kept):

```
$ dart test -j 2 test/parser/hierarchy_resolver/node_reader_types_test.dart -n 'unreadable'
+0 -1: a $ spec whose generated part is unreadable records its clean name [E]
  Expected: Set:['Imported']
    Actual: Set:[]
     Which: does not contain 'Imported'

$ dart test -j 2 test/parser/hierarchy_resolver/resolver_type_helpers_test.dart -n 'unreadable'
+0 -1: an imported @ZorphyValue whose generated part is unreadable is a command payload [E]
  Expected: empty
    Actual: WhereIterable<ZorphyDiagnostic>:[
              ZorphyDiagnostic:ZORPHY_E004: $ScrapePageIntent — intent field "target" has type "ImportedData" with no canonical command wire envelope.
              --> fix: replace `ImportedData` with a `@ZorphyValue` command payload.
            ]

$ dart test -j 2 test/shared_part_builder_test.dart -n 'unreadable part'
+0 -1: an imported value with an unreadable part keeps its codec [E]
  Zorphy v3 archetype diagnostics:
  ZORPHY_E004: $ProbeIntent — intent field "data" has type "Imported" with no canonical command wire envelope.
    --> fix: replace `Imported` with a `@ZorphyValue` command payload.
```

**GREEN:**

```
$ dart test -j 2 test/parser/hierarchy_resolver/node_reader_types_test.dart \
    test/parser/hierarchy_resolver/resolver_type_helpers_test.dart \
    test/shared_part_builder_test.dart
+40: All tests passed!
```

Cycle 3 also resolves the maintainability finding: `_cleanArchetypeName` is
documented as the leading-prefix-only variant on purpose (`$` is legal
INSIDE a Dart identifier, and the result is matched exactly against a
generated class name, unlike the display-oriented `_cleanName`).

---

## Cycle 4 — the same-phase fallback requires a declared generated part

CI on #1282 (run 51280495072) went red on
`test/runtime/hierarchy_resolver_evaluated_test.dart`: the #606 review test
rejects an imported `@ZorphyValue` without codec metadata, but
`_samePhaseWireName` accepted any `$` spec whose clean-name class was absent —
including a library that declares no generated part at all, where no class will
ever carry the wire contract. The open review on #1282
(`node_reader_wire_types.dart`, "Check that the library includes the expected
generated part") names the same gap, and the mutation-scope inventory rejected
the two new parts, which the PR never declared.

**RED evidence** (before the fix):

```
$ dart test test/runtime/hierarchy_resolver_evaluated_test.dart --plain-name \
    'diagnostics #606 review rejects an imported @ZorphyValue without codec metadata'
+0 -1: diagnostics #606 review rejects an imported @ZorphyValue without codec metadata [E]
  Bad state: No element
  dart:collection                                              ListBase.singleWhere
  test/runtime/hierarchy_resolver_evaluated_test.dart 1330:15  main.<fn>.<fn>.<fn>

$ dart test test/mutation_scope_inventory_test.dart
+0 -1: ... every hand-written source is swept, adapter-excluded, or declared [E]
  Expected: empty
    Actual: [
              'zorphy/lib/src/parser/hierarchy_resolver/node_reader_wire_types.dart',
              'zorphy/lib/src/parser/hierarchy_resolver/resolver_value_helpers.dart'
            ]
```

**Fix:** `_declaresGeneratedPart` reads the source-declared `part` directives
(`LibraryFragment.partIncludes`, still visible while build_runner refuses to
serve the same-phase part) and `_samePhaseWireName` returns the clean name only
when the library declares a `.zorphy.dart` part. The two new parts join
`mutation-scope.xml` and `mutation-weights.txt` (56 and 35 mutants, measured by
the gate's dry census), and `mutationUngradedBudget` rises 103 -> 105 for
exactly those two files until the ratchet sweeps them.

**GREEN:**

```
$ dart test -j 2 test/parser/hierarchy_resolver/node_reader_wire_types_test.dart \
    test/parser/hierarchy_resolver/resolver_type_helpers_test.dart
+11: All tests passed!
$ dart test test/runtime/hierarchy_resolver_evaluated_test.dart
+52: All tests passed!
$ dart test test/shared_part_builder_test.dart
+22: All tests passed!
$ dart test test/mutation_scope_inventory_test.dart
+12: All tests passed!
$ dart format <the five touched Dart files>  -> Formatted 5 files (0 changed)
$ dart analyze lib/src/parser/hierarchy_resolver/node_reader_wire_types.dart
No issues found!
```
