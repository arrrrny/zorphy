---
feature: 1272-intent-imported-value-fields
branch: fix/issue-1272
stack: dart
test_command: "cd zorphy && dart test -j 1 test/generation/issue_1272_imported_intent_value_test.dart"
full_suite_command: "cd zorphy && dart test -j 2"
analyzer_command: "cd zorphy && dart analyze --fatal-infos lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart lib/src/parser/hierarchy_resolver/node_reader_types.dart"
status: green
---

# Test List — 1272: imported @ZorphyValue/@ZorphyUnion intent fields

Every behavior traces to an acceptance criterion (AC) of
[arrrrny/zorphy#1272](https://github.com/arrrrny/zorphy/issues/1272). States:
`pending → red → green → refactored`. Evidence per cycle lives in
`tdd/cycle-log.md` (append-only).

## Outer (acceptance) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| A1 | An `@ZorphyIntent` in library B carrying a `@ZorphyValue` (and `@ZorphyValue?`) imported from library A in the same package generates, and strict `fromWire(jsonDecode(jsonEncode(toWire)))` round-trips every payload position (bare, nullable, `List`, `Map` value, `@ZorphyUnion` root) | AC-1 | green |
| A2 | The same fields work when library A is a FOREIGN package (`package:contract_pkg/contract.dart`) | AC-1 | green |
| A3 | `intentDigest()` is deterministic across equal intents and unchanged across the wire round trip | AC-1 | green |
| A4 | A corrupt nested value is a `BoundaryErr` re-pathed under the field (`/seller`) | AC-1 | green |
| A5 | `dynamic` is rejected by both `hasCanonicalJsonForm` and `HierarchyResolver` (top level, `List<dynamic>`, `Map<String, dynamic>`, `Map<dynamic, String>`) | AC-2 | green |

## Inner (unit) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| U1 | An imported `$Spec` value is a canonical intent payload (no ZORPHY_E004) | AC-1 | green |
| U2 | A cyclic imported value terminates through the visited set | AC-1 | green |
| U3 | A union variant with an unencodable field rejects the union payload | AC-1 | green |
| U4 | A `@ZorphyValue` written as its `$Spec` is recorded in `wireElementTypes` under its CLEAN name (so the codec calls the generated class) | AC-1 | green |
| U5 | `dynamic` in every payload position reports ZORPHY_E004 | AC-2 | green |
