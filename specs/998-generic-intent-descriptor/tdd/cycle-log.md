# Cycle Log — 998: a generic `@ZorphyIntent` leaf decodes through its descriptor

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-11. Issue: arrrrny/zorphy#998.

---

## Cycle 1 — the descriptor carries decoders for a generic leaf (U1–U4)

**Test-first step.** Wrote the generic-leaf case into
`zorphy/test/emitters/intent_emitter_test.dart` (a sealed `$ProductIntent`
root and a `$BoxIntent<T>` leaf, executed as a real program) BEFORE fixing the
emitter: bound `descriptorFor<T>(decodeT:)`, decoded the payload, round-tripped
`toWire`, asked for a missing decoder, and routed the same payload through the
root's `fromWireWith`.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart`
  → `00:24 +9 -1: Some tests failed.`
  - `intents.zorphy.dart:387:50: Error: The argument type
    'Object? Function(Object?)' can't be assigned to the parameter type
    'T Function(Object?)'.` at
    `return BoxIntent.descriptorFor<T>(decodeT: decodeT)`.
  - `main.dart:23:46: Error: 'BoundaryErr' isn't a type.` (the probe's first
    draft named the result type without importing the annotation package).

**GREEN step.** Implemented (smallest change set):

- `zorphy_annotation/lib/src/zorphy_intent_descriptor.dart`:
  `fromWireWith(raw, decoders)` on the interface, documented as the generic
  seam `fromWire` delegates to.
- `zorphy/lib/src/emitters/intent_emitter.dart`:
  - `_subtreeTypeParameters` / `_bareTypeName` / `_typeParameterBound` /
    `_registryTypeArguments` — a descriptor is generic over the type parameters
    of its whole subtree, so a root can route a generic leaf.
  - `_descriptorClass` emits `fromWireWith`; a generic leaf checks each
    decoder, answers a named `BoundaryErr` when one is missing, adapts the
    plain `Object? Function(Object?)` to the codec's
    `ZorphyBoundaryResult<T> Function(raw, {mode, depth, maxDepth})`, and calls
    the leaf's static.
  - `_dispatchDecodeBody` routes a generic leaf by discriminator through the
    leaf's `descriptorFor<T>` and re-types the result onto the root.
  - `_descriptorFactory` emits `descriptorFor<T>({required T Function(Object?)
    decodeT})` on every node whose subtree is generic; the registry field
    instantiates the descriptor at each parameter's bound.
  - `_genericFromWireFailure` is deleted.

**GREEN evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart`
  → `00:07 +1: All tests passed!` (the new case)
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart
  test/runtime/intent_emitter_evaluated_test.dart`
  → `00:13 +17: All tests passed!`
- `cd zorphy_annotation && dart test test/zorphy_intent_descriptor_test.dart`
  → `+5: All tests passed!`

---

## Cycle 2 — the registry field keeps the type argument, and the payload shapes

**Test-first step.** Added failing assertions BEFORE the emitter change in
`zorphy/test/runtime/intent_descriptor_generic_test.dart`:

- the static registry field of a generic leaf must be typed at the bound
  (`ZorphyIntentDescriptor<BoxIntent<Object?>>`), never the raw
  `ZorphyIntentDescriptor<BoxIntent>` (the issue's gap-audit correction);
- a bounded parameter (`T extends num`) must read its bound from the
  declaration (`_NumBoxIntentDescriptor<num>`, `descriptorFor<T extends num>`);
- the adapted decoder's whole signature is pinned
  (`int maxDepth = 64` in the ADAPTER, not only in the intent's own static).

**RED evidence:**

- `cd zorphy && dart test test/runtime/intent_descriptor_generic_test.dart`
  → `00:00 +7 -2: Some tests failed.`
  - `a generic leaf descriptor binds its decoder and the root routes`:
    expected `static const ZorphyIntentDescriptor<BoxIntent<Object?>> descriptor
    = _BoxIntentDescriptor<Object?>._(`; actual field type
    `ZorphyIntentDescriptor<BoxIntent>`.
  - `a bounded type parameter is read from the declaration`: expected
    `ZorphyIntentDescriptor<NumBoxIntent<num>>`; actual
    `ZorphyIntentDescriptor<NumBoxIntent>`.

**GREEN step.** `intent_emitter.dart`: the static registry field's declared
type now uses the node's OWN type parameters instantiated at their bounds
(`_registryTypeArguments(node.typeParameters)`), matching the descriptor
instantiation it assigns.

**GREEN evidence:**

- `cd zorphy && dart test test/runtime/intent_descriptor_generic_test.dart`
  → `00:00 +9: All tests passed!`
- The executed generic leaf now carries `T? get maybe;` and
  `List<T> get items;` (issue correction, #272 shapes):
  `cd zorphy && dart test test/emitters/intent_emitter_test.dart`
  → `00:49 +10: All tests passed!` (null passes through without calling the
  decoder; the list decodes element-wise through the bound decoder;
  `toWire` round-trips and re-decodes both).
- `cd zorphy && dart test -j 2 test/emission/intent_descriptor_test.dart
  test/runtime/intent_emitter_evaluated_test.dart
  test/release/wire_capability_matrix_test.dart`
  → `01:02 +26: All tests passed!`
- `dart analyze` on the touched files → No issues found.

---

## Cycle 3 — the decode adapter stays runtimeType-free

**RED evidence (the full suite's release guard, before the fix):**

- `cd zorphy && dart test test/release/intent_identity_runtime_type_test.dart`
  → `00:00 +1 -1: Some tests failed.`
  - `lib/src/emitters/intent_emitter.dart must read the declared name
    (IR/descriptor) instead of asking the runtime for the type name`.
- `cd zorphy && dart test test/release/tdd_backfill_completeness_test.dart`
  → failed: `specs/998-generic-intent-descriptor` carried no
  `tdd/test-list.md`.

**GREEN step.** The adapted decoder's violations now describe the offending
value with `_boundaryDescribe(...)` (the helper the dispatch error already
uses) instead of `runtimeType.toString()`; `tdd/test-list.md` was added.

**GREEN evidence:**

- `cd zorphy && dart test test/runtime/intent_descriptor_generic_test.dart
  test/release/intent_identity_runtime_type_test.dart`
  → `00:00 +11: All tests passed!`
- `cd zorphy && dart test test/release/tdd_backfill_completeness_test.dart
  test/release/intent_identity_runtime_type_test.dart`
  → `00:00 +6: All tests passed!`

## Cycle 4 — #1592: bounded cache eviction + memoized DartFormatter

**RED evidence (the three new regression tests against the unfixed code):**
the IR/library caches cleared wholesale on overflow (dropping to 1 instead of
evicting the oldest and keeping the bound), and `_format` built a fresh
`DartFormatter` per call (not reused across identical keys).

- `cd zorphy && dart test -j 2 test/shared_part_builder/builder_core_build_test.dart test/shared_part_builder_emission_test.dart`
  → `00:29 +17 -3: Some tests failed.`
  - `the IR cache evicts the oldest entry on overflow instead of clearing all` → `Expected: <2>  Actual: <1>` (overflow `.clear()` dropped the IR cache to 1 instead of evicting the oldest and retaining 2)
  - `the library-IR cache evicts the oldest entry on overflow instead of clearing all` → `Expected: <2>  Actual: <1>` (same `.clear()` defect in the library IR cache)
  - `_format formatter memoization (#1592) reuses one DartFormatter for identical (languageVersion, trailingCommas) and rebuilds on change` → `Expected: <1>  Actual: <2>` (a fresh `DartFormatter` per call; not reused)
