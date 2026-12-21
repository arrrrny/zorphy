# TDD Cycle Log — union-typed fields keep their sealed type and GraphQL codec

Issue: arrrrny/zorphy#1238 (consumer: arrrrny/zuraffa_codegen#1328, original
gap zuraffa_codegen#1154, routing rule zorphy#1035).

A GraphQL union field is generated as `<Union>GraphqlWire`, the adapter
interface whose static `fromWire` dispatches on `__typename`. The sealed union
root implements that interface AND declares Zorphy's native `fromWire` (`kind`
discriminator). The field therefore had to choose between the adapter codec
(the `__typename` wire decodes) and the sealed root type (assignable, mock
seedable) — it could not have both.

---

## Cycle 1 — a field typed as the sealed root decodes through its interface codec

`zorphy/lib/src/parser/hierarchy_resolver/node_reader_types.dart` now records a
`wireInterfaceCodecs` entry when a wire-declaring type directly implements
exactly one non-generic interface that declares its own qualifying `fromWire`.
The interface is preferred over the type's own codec (a fallback rule can never
fire: the sealed root declares a qualifying native `fromWire` too). The
boundary codec, the patch envelope and the intent codec decode through the
interface and cast the value back to the field type.

**RED evidence.** Against the unfixed tree (`zorphy/lib` changes stashed), the
final probe printed:

- `cd zorphy && dart test -j 2 test/generation/issue_1238_union_interface_wire_test.dart`
  → `00:37 +0 -1: Some tests failed.`

```
decode: FAIL: Bad state: Boundary decode failed for target type Doc with 1 violation: /price/kind expected String (one of: price_range, price_single) but got null;
patch: FAIL: Bad state: Boundary decode failed for target type DocPatch with 1 violation: /price/kind expected String (one of: price_range, price_single) but got null;
mock: FAIL: Unsupported operation: DocMockData has no seedable value: wirePrice is PriceGraphqlWire, which this emitter cannot seed
```

**GREEN step.** The same probe passes every path:

- `cd zorphy && dart test -j 2 test/generation/issue_1238_union_interface_wire_test.dart`
  → `00:18 +1: All tests passed!`

The wire-capability matrix group pins the same probe across all three
consumption paths:

- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart -n 'union interface'`
  → `00:23 +1: All tests passed!`
