# TDD Cycle Log — 811: set equality materializes its right-hand side once

Scope: `_setEquals` in `zorphy_annotation/lib/src/equality.dart` — the `Set`
branch of the deep comparator that generated `operator ==` routes a collection
field through (#285, #294, #608).

The behaviour under change is a cost, not a verdict: the comparison's answer is
already correct, but it rebuilt an indexable view of the right-hand set on every
element instead of once per comparison.

## Cycle 1 — RED

The waste is invisible to an equality assertion, so the test makes it
observable: a `Set` subclass that counts `toList()` calls. `_setEquals` compares
`a` against `b` element by element and needs an indexable view of `b`; building
it inside the loop costs `n` materializations for an already O(n²) total.

**RED evidence (commands run, outputs excerpted):**

```bash
cd zorphy_annotation && dart test test/set_equality_materialization_test.dart
```

  → `00:00 +4 -3: Some tests failed`:

```text
  Expected: <1>
    Actual: <3>
  Expected: <1>
    Actual: <200>
  Expected: <1>
    Actual: <3>
```

Three nested-map elements cost three materializations; the 200-element
reverse-ordered set (the worst case for a first-match scan) cost 200.

The first draft of the third case asserted one materialization for a size
mismatch and reported `Actual: <0>` — the length check settles that question
before any scan, so the test was wrong, not the code. It now pins the
short-circuit as its own property (0 materializations), and a separate case pins
"equal size, one differing member" at exactly one.

## Cycle 2 — GREEN

`b.toList(growable: false)` is built once, after the length check and before the
element loop. The `b.contains(element)` fast path is documented in place: an
`==` match identifies a unique member (a set dedups by `==`/`hashCode`, so two
distinct elements of `a` cannot both claim it), which is why it needs no entry in
`consumed`.

```bash
cd zorphy_annotation && dart test test/set_equality_materialization_test.dart
```

  → `00:00 +7: All tests passed!`

## No-regression checks

- `zorphy_annotation/test/equality_test.dart`: **18 passing** (the deep-equality
  contract from #608, unchanged).
- `zorphy/test/runtime/equality_evaluated_test.dart` +
  `zorphy/test/generation/nested_collection_equality_test.dart`: **29 passing**
  (the kill suite and the production-composer wire round-trip proof).
- `zorphy_annotation`: full `dart test` — **163 passing** plus one pre-existing
  `annotations_test` failure ("no archetype declares a codegen toggle
  parameter") that fails identically with these changes stashed.
- `dart analyze` + `dart format`: clean.

## What this does not change

The verdict. Every case in the corpus answers as before; only the allocation
count moves. The scan remains O(n²) in the worst case, which is fine for the
small sets value fields hold — the doc comment on `_setEquals` says so.
