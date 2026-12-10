# Test List — 883: `intent_emitter.dart` mutation coverage

Behaviour under change: `zorphy/lib/src/emitters/intent_emitter.dart` moves out
of `mutation-sweep-backlog.txt` and into `mutation-scope.xml`, because the sweep's
test command now reaches its output. The promotion is only honest if the suite
that grades it can observe what the emitter emits — a promoted file whose tests
never touch it scores as a file with no assertions.

The RED record for each cycle lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test | State |
|---:|---|---|---|
| 1 | The codec's configured recursion bound reaches the emitted `fromWire`, so `maxDepth: 32` emits `int maxDepth = 32` and an unbounded codec keeps 64 | `zorphy/test/emission/generic_boundary_codec_test.dart` (`the configured recursion bound reaches fromWire`) | green |
| 2 | The runtime suite reaches the intent emitter's actual output — the property that makes the promotion meaningful | `zorphy/test/runtime/intent_emitter_evaluated_test.dart` | green |
| 3 | The last survivor the ladder left (`maxDepth: 64` → `-64`) is killed, so the file is not "promoted and surviving" | `zorphy/test/runtime/intent_emitter_evaluated_test.dart` | green |
| 4 | The file is declared in `mutation-scope.xml`, absent from `mutation-sweep-backlog.txt`, and its measured mass is recorded in `mutation-weights.txt` | `zorphy/test/release/mutation_scope_inventory_test.dart` | green |
| 5 | The one-file sweep grades 16 mutants with 0 undetected, and the full runtime suite stays green | `tdd/cycle-log.md` (cycles 2 and 3: `Undetected Mutations: 0 (0.00%)`, `07:07 +1415: All tests passed!`) | green |

## Driven by the change, not by the spec

| Behavior | Test |
|---|---|
| The scanner's unreachable arms stay gone (the same port this branch carries) | `zorphy/test/runtime/declaration_scanner_survivors_test.dart` |
| The scope inventory stays complete as files move between the manifest and the backlog | `zorphy/test/release/mutation_scope_inventory_test.dart` |

## Notes

- A promotion is a claim that the file is graded, not that it is covered. Cycle 1
  exists because the first probe measured the opposite: 16 mutants, all
  undetected, in a file the backlog said was merely "unswept".
