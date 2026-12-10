# TDD Cycle Log — 883: intent_emitter mutation coverage

Append-only evidence. Scope: promote
`zorphy/lib/src/emitters/intent_emitter.dart` from
`zorphy/mutation-sweep-backlog.txt` into `zorphy/mutation-scope.xml` once
`test/runtime` reaches the emitter's output.

---

## Cycle 1 — RED: the configured recursion bound never reaches `fromWire`

**Test-first step.** Added `the configured recursion bound reaches fromWire` to
`zorphy/test/emission/generic_boundary_codec_test.dart` BEFORE the codec
change: a `BoundaryCodecEmitter(maxDepth: 32)` must emit `int maxDepth = 32`,
and an unbounded codec keeps the pre-#384 `64`.

**RED evidence (commands run from `zorphy/`):**

- `dart test -j 2 test/emission/generic_boundary_codec_test.dart`
  → `00:00 +7 -1: ... [E]`:
  - `Expected: contains 'intmaxDepth=32'`
  - `Actual: ... intmaxDepth=64 ...` (the emitted signature ignored the
    codec's configured bound)
  - `00:00 +8 -1: Some tests failed.`

**GREEN step.** `zorphy/lib/src/emission/boundary_codec_emitter.dart`:
`fromWire`'s `maxDepth` default is the codec's own configured `maxDepth`
(falling back to 64), not a second hardcoded 64. Every existing call site
passes 64 or nothing, so emitted output is unchanged for them.

**GREEN evidence:**

- `dart test -j 2 test/emission/generic_boundary_codec_test.dart`
  → `00:00 +9: All tests passed!`

---

## Cycle 2 — RED → GREEN: the emitter's output is not reached by `test/runtime`

**RED evidence.** `intent_emitter.dart` was declared in the backlog. A one-file
sweep with a no-op test command measured 16 mutants, all undetected; the first
probe after adding `zorphy/test/runtime/intent_emitter_evaluated_test.dart`
left exactly one survivor (`maxDepth: 64` → `-64`), the one cycle 1 made
observable.

**GREEN evidence (commands run from `zorphy/`):**

- `dart run mutation_test -f xunit -o <out> <one-file scope>`:
  `Total tests: 16`, `Undetected Mutations: 0 (0.00%)`,
  `Timeouts: 0`, `Not covered by tests: 0`,
  `Success: true, Quality rating: A`
- `dart test -j 2 test/release test/emission test/runtime`
  → `07:07 +1415: All tests passed!`

**Promotion.** `intent_emitter.dart` moved from the registry into
`mutation-scope.xml`, its 16-mutant mass added to `mutation-weights.txt`, and
`mutationBacklogBudget` lowered 27 → 26.
