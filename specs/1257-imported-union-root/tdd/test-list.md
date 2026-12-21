# TDD Test List — 1257: build resolver cannot see a union root declared in an imported library generated part

Feature: a field whose type names a union root declared in another
same-package library's generated part keeps the union interface's wire codec
(the #1238 routing) and the union's mock seed (#1084), even though the part is
unreadable while the importing library resolves.

The RED evidence for the behavior rows lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | An entity field typed as a union root from another library emits the union interface's `fromWire` in the entity boundary codec, not the root's native kind decoder | `zorphy/test/shared_part_builder_test.dart` (`an imported union root keeps its interface codec`) | DONE |
| 2 | `SearchResult.fromWire({'price': {'__typename': 'PriceRange', ...}})` decodes without a `/price/kind` violation | `/var/tmp/...-repro` probe (`dart test test/graphql/vendure_compiles_clean_test.dart`), exercised end to end through real build_runner | DONE |
| 3 | `SearchResultMockData.single()` seeds that field through the union's `<Union>MockData` | same probe; the seed was already emitted by name and stays green | DONE |
| 4 | Same-library union behavior and the existing zorphy suite stay green | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart`, `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |

## Resolver rows (the fail-closed and precedence rules)

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 5 | The spec is found through an export chain (a barrel), not only a direct import | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` (`the root is recovered from the spec the source library declares`) | DONE |
| 6 | A spec implementing two qualifying wire interfaces records nothing | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` (`a spec with two candidate interfaces records nothing`) | DONE |
| 7 | A spec with no wire interface records nothing | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` (`a spec with no wire interface records nothing`) | DONE |
| 8 | A type with no spec records nothing | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` (`a type with no spec records nothing`) | DONE |
| 9 | A resolved type keeps its own interface over a same-named spec | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` (`a resolved type keeps its own interface over its spec`) | DONE |

## Not in this PR (named, not silently dropped)

- **Making the part readable to the analyzer.** build_runner's asset graph
  refuses a same-phase output by design; a `required_inputs: [".zorphy.dart"]`
  entry only reorders builders (it never widens `isReadableId`) and would be a
  self-cycle. The recovery above needs no build-graph change.
- **A union root whose SPEC is also unresolved** (declared in a generated
  part): there is no source-declared element left to read; the field keeps
  today's native-decoder fallback.
