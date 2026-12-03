# Test List — 560: sealed union root `toWire`

Scope: `zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/test/emission/sealed_union_root_to_wire_test.dart`.

| Behavior | Test | State |
|---|---|---|
| A sealed union root does not emit the unreachable `final value = this; …` dispatch body. | `test/emission/sealed_union_root_to_wire_test.dart` | DONE |
| The sealed union root emits an abstract `toWire` declaration with no body. | `test/emission/sealed_union_root_to_wire_test.dart` | DONE |
| A concrete leaf keeps its concrete `toWire` body and mutable `maxDepth = 64` signature. | `test/emission/sealed_union_root_to_wire_test.dart` | DONE |

**RED evidence:** see `specs/560-sealed-union-root-to-wire/tdd/cycle-log.md`.

**GREEN evidence:** `dart test -j 2 test/emission/sealed_union_root_to_wire_test.dart` → `All tests passed!`.