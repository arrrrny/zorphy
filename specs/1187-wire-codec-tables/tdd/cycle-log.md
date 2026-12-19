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
