# TDD Cycle Log — 608: deep value equality for generated collection fields

Scope: `zorphy_annotation/lib/src/equality.dart` — the `ZorphyCollections`
entry point every generated `operator ==` / `hashCode` routes a collection field
through (#285, #294).

The behaviour under change: two values whose collection field holds the same
CONTENTS must compare equal and hash equal, at every nesting level, including
after a wire codec or a JSON transport rebuilds the collections.

## Cycle 1 — RED, minimal reproduction against the published 3.0.4

A throwaway package pinned to `zorphy_annotation: 3.0.4` (the release users
have) calling the public entry point:

```bash
cd /tmp/zq && dart run bin.dart
```

```text
top-level a == b            : false  (expected false, distinct)
nested value identical      : false
ZorphyCollections.equals    : false  <-- should be true
ZorphyCollections.hash eq   : false
flat maps equals            : true
lists of maps equals        : false <-- should be true
```

Flat collections compared correctly, so the defect is specifically the NESTED
level: the entry point forwarded to the shallow patch-diff helper, whose map and
list branches compare a nested value with `!=` (identity).

## Cycle 2 — RED, the two tests that pin the contract

`zorphy_annotation/test/equality_test.dart` (new `ZorphyCollections` groups) and
`zorphy/test/generation/nested_collection_equality_test.dart` (new; executes the
production `ArchetypeComposer` output for an entity with
`Map<String, Object?>` and `List<Map<String, Object?>>` fields) were written
first, then the fix was reverted to the shallow delegation to prove both fail.

**RED evidence (commands run, outputs excerpted):**

```bash
cd zorphy_annotation && dart test test/equality_test.dart
```

  → `00:41 +0 -1: Some tests failed` — `ZorphyCollections.hash agrees with
    equals equal nested values hash equal`:

```text
  Expected: 'true'
    Actual: 'false'
```

```bash
cd zorphy && dart test test/generation/nested_collection_equality_test.dart
```

  → `00:41 +0 -1: Some tests failed` — the composed program's own output:

```text
  Expected: 'true'
    Actual: 'false'
            Expected: true
              Actual: false
```

The runtime proof additionally reported the generated source it executed, so the
failure is the generated `fromWire(toWire(v)) != v`, not a harness artifact.

## Cycle 3 — GREEN

`ZorphyCollections.equals` / `.hash` now delegate to `_deepEquals` / `_deepHash`,
and the comparator gained the `Set` branch the shallow helper had (a set of
rebuilt nested collections compared by identity, because `Set.contains` hashes
by `==`). The shallow pair is untouched: it still backs the patch-diff emitters.

```bash
cd zorphy_annotation && dart test test/equality_test.dart
```

```text
00:00 +16: All tests passed!
```

```bash
cd zorphy && dart test test/generation/nested_collection_equality_test.dart
```

```text
00:40 +1: All tests passed!
```

## Cycle 4 — one existing test had pinned the defect

`zorphy/test/runtime/equality_evaluated_test.dart` asserted
`ZorphyCollections.equals([[1]], [[1]])` was **false** — the defect as the
contract. It now pins deep equality, hashing agreement, and keeps the scalar
fallback's argument order (an asymmetric `operator ==` is still honoured).

```bash
cd zorphy && dart test test/runtime/equality_evaluated_test.dart
```

```text
00:00 +24: All tests passed!
```

## No-regression checks

- `zorphy`: `dart test test/generation test/runtime` → **1186 passing**.
- `zorphy`: `dart test` (full) → **1974 passing**; the only reds are 7
  `test/cli` `TimeoutException`s raised while a concurrent `mutation_test` run
  saturated the machine — no assertion failures. `test/cli` alone passes
  **74/74** on an idle machine.
- `zorphy_annotation`: `dart test` → **154 passing**; the single
  `annotations_test` red reproduces on `master` with this change stashed, so it
  is pre-existing and unrelated.
- `dart analyze` + `dart format`: clean in both packages.

## Downstream proof

`zuraffa_codegen#145`'s idempotency round trip
(`ZfaIdempotencyStorage … across handle close and reopen`, Jsonl + Sqlite) was
failing on this defect: the reopened and original records printed identically and
compared unequal. With this fix and `zuraffa_core` `release/dev.7`,

```bash
cd zuraffa_codegen && dart test test/factories/durable_storage_factory_test.dart
```

```text
00:13 +2: All tests passed!
```

## Cycle 5 — the fast-path match was not consumed

Follow-up of issue #830 (review findings orphaned by PR #805). `_setEquals`
matched an `==` member through `Set.contains` but never marked that candidate
used, so a later element that was only DEEP-equal to it could claim the same
member. `a = {shared, [7]}` vs `b = {shared, [9]}` returned `true` one way and
`false` the other, and `_setHash` disagreed with the verdict. The scan now
consumes every match, exact or deep, and has no separate fast path to exempt.

**RED evidence:**

```bash
cd zorphy_annotation && dart test test/equality_test.dart
```

  → `00:00 +15 -1: Some tests failed` — `ZorphyCollections.equals a
    fast-path match is consumed, not reused by a deep scan`:

```text
  Expected: false
    Actual: <true>
```

**GREEN:** the same command after the fix:

```text
00:00 +27: All tests passed!
```

`zorphy`'s equality suites stay green too:
`dart test test/runtime/equality_evaluated_test.dart test/generation/nested_collection_equality_test.dart`
→ `00:21 +29: All tests passed!`.
