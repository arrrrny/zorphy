# TDD Cycle Log — Issue #1187 (typed wire codec tables)

Append-only evidence for the `zorphy_annotation/lib/src/wire_codec_table.dart`
and `zorphy/lib/src/emission/wire_codec_table_emitter.dart` change carried by
`feat/issue-1187`.

Companion suites:

- `zorphy_annotation/test/wire_codec_table_test.dart` — the contract's
  round-trip and fail-closed behavior.
- `zorphy/test/emission/wire_codec_table_emitter_test.dart` — the emitted
  table shape per family root.
- `zorphy/test/runtime/wire_codec_table_evaluated_test.dart` — the composed
  part compiled and executed by a spawned runner.

---

## Cycle 1 — RED: the annotation contract does not exist yet

**Test-first step.** `zorphy_annotation/test/wire_codec_table_test.dart` was
written before the contract: it builds a `ZorphyWireCodecTable<Object?>` from
two `ZorphyWireCodecEntry` values and asserts `typeNames`, `entryFor`,
`typeNameOf`, the encode/decode round trip, and the fail-closed nulls for an
unknown type name, an unregistered value, a malformed wire and an empty table.

**RED evidence (command run, output excerpted):**

- `cd zorphy_annotation && dart test test/wire_codec_table_test.dart -j 2`
  → `00:00 +0 -1: Some tests failed.`; excerpt:
  - `test/wire_codec_table_test.dart:29:46: Error: Method not found: 'ZorphyWireCodecEntry'.`
  - `test/wire_codec_table_test.dart:45:10: Error: 'ZorphyWireCodecTable' isn't a type.`

**GREEN step.** Added `zorphy_annotation/lib/src/wire_codec_table.dart` (the
pure-Dart entry + table contract, zero imports) and exported it from
`zorphy_annotation.dart`.

**GREEN evidence.**

- `cd zorphy_annotation && dart test test/wire_codec_table_test.dart -j 2`
  → `00:00 +7: All tests passed!`

## Cycle 2 — RED: the generator emits no table

**Test-first step.** `zorphy/test/emission/wire_codec_table_emitter_test.dart`
was written before `WireCodecTableEmitter`: it resolves an intent family, a
union family, an entity, a generic leaf and a local-node filter from real
analyzer sources, then asserts the emitted tables.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/emission/wire_codec_table_emitter_test.dart -j 2`
  → `00:00 +0 -1: Some tests failed.`; excerpt:
  - `Error when reading 'lib/src/emission/wire_codec_table_emitter.dart': No such file or directory`
  - `Error: Couldn't find constructor 'WireCodecTableEmitter'.`

**GREEN step.** Added `WireCodecTableEmitter` and wired it into
`ArchetypeComposer.compose` through `_addWireCodecTableFragments`.

**GREEN evidence.**

- `cd zorphy && dart test test/emission/wire_codec_table_emitter_test.dart -j 2`
  → `00:25 +4: All tests passed!`

## Cycle 3 — RED: the composed part carries no table

**Test-first step.** `zorphy/test/runtime/wire_codec_table_evaluated_test.dart`
composes the real part for an intent + union fixture, writes it beside a
runner, and executes that runner with `dart run`: the table must round-trip
`AddToCartIntent` and `Paid`, and answer `null` for an unknown type name and an
unregistered value. The RED was taken against the unwired composer (the
`_addWireCodecTableFragments` call temporarily disabled), which is exactly the
seam the test guards.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/runtime/wire_codec_table_evaluated_test.dart -j 2`
  → `00:07 +0 -1: Some tests failed.`; excerpt:
  - `Expected: contains 'final class CartIntentWireCodecs'`
  - `Actual: 'sealed class PaymentStatus\n'`
  - `Which: does not contain 'final class CartIntentWireCodecs'`

**GREEN step.** Restored the composer wiring; nothing else changed.

**GREEN evidence.**

- `cd zorphy && dart test test/runtime/wire_codec_table_evaluated_test.dart -j 2`
  → `00:08 +1: All tests passed!`

## Cycle 4 — RED: `encodeWire` throws on a match outside the table type

**Review finding (PR #1188, 🔵):** `entry.encode(value as Base)` ran outside
any guard, so a hand-written entry whose `matches` accepts a value that is not
`Base` threw a `TypeError` despite the documented total/fail-closed contract.

**Test-first step.** Added
`ZorphyWireCodecTable a match outside the table type fails closed instead of throwing`
to `zorphy_annotation/test/wire_codec_table_test.dart`: a `ZorphyWireCodecTable<_Dog>`
holding an entry whose predicate accepts a `_Cat`.

**RED evidence (command run, output excerpted):**

- `cd zorphy_annotation && dart test test/wire_codec_table_test.dart -j 2`
  → `00:00 +6 -1: Some tests failed.`; excerpt:
  - `type '_Cat' is not a subtype of type '_Dog' in type cast`
  - `package:zorphy_annotation/src/wire_codec_table.dart 96:59  ZorphyWireCodecTable.encodeWire`

**GREEN step.** `encodeWire` now answers `null` when the value is not a
`Base` before walking the entries; the cast stays (the type parameter does
not promote) but is unreachable for a non-`Base` value.

**GREEN evidence.**

- `cd zorphy_annotation && dart test test/wire_codec_table_test.dart -j 2`
  → `00:00 +8: All tests passed!`

## Cycle 5 — RED: `_concreteLeaves` walks breadth-first, not depth-first

**Review finding (PR #1188, 🔵):** `queue.removeFirst()` plus
`queue.addAll(node.directSubTypes)` is level-order, while the doc promised
"depth-first in declaration order" — and the order is observable in
`typeNames` and first-match `matches`.

**Test-first step.** Added
`concrete leaves are walked depth-first in declaration order` to
`zorphy/test/emission/wire_codec_table_emitter_test.dart` with a nested
`TreeIntent → BranchIntent → LeftIntent` plus a sibling `RightIntent`.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/emission/wire_codec_table_emitter_test.dart -j 2`
  → `00:18 +4 -2: Some tests failed.`; excerpt:
  - `Failing tests:`
  - `  test/emission/wire_codec_table_emitter_test.dart: concrete leaves are walked depth-first in declaration order`

**GREEN step.** The walk pushes `node.directSubTypes.reversed` with
`addFirst`, so the first-declared child (and its whole subtree) is visited
before its later siblings.

**GREEN evidence.**

- `cd zorphy && dart test test/emission/wire_codec_table_emitter_test.dart -j 2`
  → `00:18 +6: All tests passed!`

## Cycle 6 — RED: leaf-named table and unguarded `<Root>WireCodecs` name

**Review findings (PR #1188, 🟡):** `compose` runs on the per-library
RE-ROOTED IR, so a leaf's library minted `AddToCartIntentWireCodecs` (a
leaf-named, fragmented family table); and the new top-level table class was
missing from `_assertNoTopLevelNameCollisions`.

**Test-first step.**

- `zorphy/test/emission/wire_codec_table_emitter_test.dart`:
  `a re-rooted leaf emits no leaf-named table` builds a `PolymorphicIr` rooted
  at `AddToCartIntent` (a non-root leaf).
- `zorphy/test/emission/archetype_composer_test.dart`:
  `zorphy#1187 — the <Root>WireCodecs table name is reserved a model class named like the table is refused`
  declares `$CartIntentWireCodecs` beside the `$CartIntent` family.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test test/emission/wire_codec_table_emitter_test.dart -j 2`
  → failed `a re-rooted leaf emits no leaf-named table`; excerpt:
  - `Actual: 'final class AddToCartIntentWireCodecs {\n'`
- `cd zorphy && dart test test/emission/archetype_composer_test.dart -j 2 --name 'model class named like the table is refused'`
  → `00:09 +0 -1: Some tests failed.` (no `ArgumentError` was thrown; the
  composed part carried the colliding table)

**GREEN step.** `WireCodecTableEmitter` now emits only for the family ROOT
(`root.isSealedRoot`) and exposes `tableClassNames`; the composer's
`_assertNoTopLevelNameCollisions` reads that same set and refuses a model named
`<Root>WireCodecs`. The public contract documents that a cross-library family
is covered only for the leaves its root library declares (fail-closed `null`
elsewhere).

**GREEN evidence.**

- `cd zorphy && dart test test/emission/wire_codec_table_emitter_test.dart -j 2`
  → `00:18 +6: All tests passed!`
- `cd zorphy && dart test test/emission/archetype_composer_test.dart -j 2`
  → `00:43 +15: All tests passed!`
- `cd zorphy && dart test test/runtime/wire_codec_table_evaluated_test.dart -j 2`
  → `00:12 +1: All tests passed!`

## Cycle 7 — de-flake: explicit timeout and one shared fixture

**Review finding (PR #1188, 🟡):** the first analyzer fixture resolution costs
~23-25s, and under `-j 2` contention the emitter test crossed package:test's
default 30s timeout.

**Change (harness-only, no behavior to falsify).**
`zorphy/test/emission/wire_codec_table_emitter_test.dart` declares
`@Timeout(Duration(minutes: 3))` and resolves the `_families` fixture once
through a shared future reused by every test that needs it.

**Evidence.** `cd zorphy && dart test test/emission/wire_codec_table_emitter_test.dart -j 2`
→ `00:18 +6: All tests passed!` (the whole file now finishes in ~18s of test
time with the fixture resolved once).
