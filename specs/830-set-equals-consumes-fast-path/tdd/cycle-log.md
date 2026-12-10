# TDD Cycle Log — 830: the set-equality `==` fast path consumes its match

Scope: `_setEquals` in `zorphy_annotation/lib/src/equality.dart` — the `Set`
branch of the deep comparator that generated `operator ==` routes a collection
field through (#285, #294, #608, #811).

#811 gave that branch a `consumed` index set, so two elements of `a` cannot both
take the same *deep* match, and documented the `b.contains(element)` fast path as
needing no `consumed` entry: "an `==` match identifies a unique member of `b`".

That covers two elements claiming one member by `==`. It does not cover a member
claimed by `==` and then claimed AGAIN by a later element that only deep-equals
it — and that is reachable, because `==` on a nested list/map is identity, so a
`Set<Object?>` holds a member and an identity-distinct copy of its contents side
by side. The fast path left the member free, the copy deep-matched it, and `b`'s
remaining member went unmatched: `equals` answered `true` in one argument order
and `false` in the other, and `_setHash` disagreed with it in the `true`
direction.

## Cycle 1 — RED

The regression test builds exactly that shape: `shared` is one nested map and
sits in BOTH sets; `copy` is an identity-distinct map with the same contents and
sits in `a` only; `other` is a map with different contents and sits in `b` only.
`a = {shared, copy}` and `b = {shared, other}` are NOT equal — `other` has no
partner — so the verdict must be `false` in both argument orders.

**RED evidence (commands run, output excerpted):**

```bash
cd zorphy_annotation && dart test test/equality_test.dart
```

  → `00:00 +18 -1: Some tests failed`:

```text
  Expected: false
    Actual: <true>

  package:matcher                expect
  test/equality_test.dart 206:9  main.<fn>.<fn>
```

The failing assertion is `expect(ZorphyCollections.equals(a, b), isFalse)`; the
reverse order already answered `false`, which is the asymmetry itself — and the
reason the bug survived #805's suite, whose set cases shared no instance between
the two operands.

## Cycle 2 — GREEN

`_setEquals` now keys the materialized candidates by the relation `Set.contains`
uses — a `Map<Object?, int>` of candidate to index — and consumes the index the
fast path matched, `consumed.add(exact)`, exactly as the deep scan consumes the
index it matched. The two paths are then one ledger: every member of `b` is spent
at most once, by whichever path found it.

Nothing else moves. The length check still settles size mismatches before any
materialization, `candidates` is still built once per comparison (#811), and the
`--deep` cost of the nested scan is unchanged (worst case O(n²), documented in
place).

```bash
cd zorphy_annotation && dart test test/equality_test.dart
```

  → `00:00 +19: All tests passed!`

## Cycle 3 — the fall-through when the exact index is spent

Cycle 1's case iterates the identical member first, so it only ever reaches
`consumed.add(exact) == true`. Line 185's THIRD outcome — `indexOf` names an
index an earlier element already spent — stayed dark, and the guard's return
value could be deleted with the suite still green.

The two cases added here put the identity-distinct copy FIRST, so it deep-claims
`shared`'s index and the identical `shared` then arrives with its own index
spent: `a = {copy, shared}` against `b = {shared, other}` must be `false` (the
fall-through's not-found path), and against `b = {shared, twin}` — all three
deep-equal — must be `true` with equal hashes (its found path).

**RED evidence — the guard-less mutant, killed by exactly the new case:**

```bash
# mutant: if (exact != null) { consumed.add(exact); continue; }
cd zorphy_annotation && dart test test/equality_test.dart
```

  → `00:00 +20 -1: Some tests failed`:

```text
  Expected: false
    Actual: <true>
  test/equality_test.dart 226:9  main.<fn>.<fn>
```

Only `a spent exact index falls through instead of being re-claimed` fails; the
positive twin still passes, which is what makes it a twin rather than a
duplicate. Restored to `consumed.add(exact)`, the same file is green.

```bash
cd zorphy_annotation && dart test test/equality_test.dart
```

  → `00:00 +21: All tests passed!`

## No-regression checks

- `zorphy_annotation/test/equality_test.dart`: **21 passing** — the deep-equality
  contract from #608 plus the fast-path case and the two fall-through cases.
- `zorphy_annotation/test/set_equality_materialization_test.dart`: **7 passing** —
  #811's single-materialization cost contract still holds (the new index map
  reads the already-materialized list and calls `toList()` zero extra times).
- `zorphy/test/runtime/equality_evaluated_test.dart` +
  `zorphy/test/generation/nested_collection_equality_test.dart`: **29 passing** —
  the runtime kill suite and the production-`ArchetypeComposer` wire round-trip
  proof that exercises the real generated `==`/`hashCode`.
- `dart format` and `dart analyze` on both touched files: clean, no issues.

## What this does not change

- The shallow pair (`zorphyCollectionEquals` / `zorphyCollectionHash`) that backs
  the patch-diff emitters is untouched; only the deep `ZorphyCollections` path
  moves.
- No public API, no generated `.zorphy.dart` output, no version bump.
- The whole suite is deferred to the merge gate — this PR ran the touched slice
  only (`zorphy annotation/test/{equality,set_equality_materialization}_test.dart`
  and `zorphy/test/{runtime/equality_evaluated,generation/nested_collection_equality}_test.dart`).
