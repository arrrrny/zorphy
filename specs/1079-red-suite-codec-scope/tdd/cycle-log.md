# TDD Cycle Log: red-suite codec scope + probe fidelity

Scope: two of the four causes behind master's red suite (`3002 passed, 20 failed,
1 skipped`), reproduced on `bdf39ef2` and at the shipped `v3.8.2` tag.

The working copy for this task was `~/releases/z-1079`; that label is the task's
directory name, NOT zorphy issue #1079 (which is the mock-seed-hint gap).

- **B — a generic DISPATCH node's codec.** The golden guard said a generic
  dispatch root has no wire surface; the emitter emits one.
- **C — the emitted-fixture probes.** `implements_non_class` in `issue_972`'s
  probe, plus two further emitter defects the same probes surfaced
  (`issue_231`: a renamed type parameter leaking into a subclass codec;
  `issue_223`: stale single-line header expectations).

---

## Cycle 1 — a generic DISPATCH root and child DO emit a bounded codec

**Behavior.** `sealed class Box<T>` with a generic leaf below it emits
`static ZorphyBoundaryResult<Box<T>> fromWire<T>(raw, decodeT, …)` that forwards
its decoder positionally to `Filled.fromWire<T>`, and `Map<String, Object?>
toWire({… Function(T value, …)? encodeT, …})`. The patch and mock surfaces stay
fail-closed on the same node.

**Why this is not an emitter defect.** The guard quoted ZRP-009 (#272): "a
dispatch `fromWire` would have to forward the decoders to a leaf's own
re-declared static, which the IR cannot express". #1060 made the IR express
exactly that. The proof is executable, not a reading of the emitter:
`wire_capability_matrix_test.dart`'s `generic union honors the matrix (#1060)`
row composes this shape, compiles it and RUNS it, and passes on this branch —
which is what AGENTS.md rule 5 requires of a behavior before it may land. So the
guard is obsolete and the expectation moves to the new contract; the assertions
are replaced by STRONGER ones (the codec parameter list and the forwarded call
are now named), never deleted.

**RED evidence:**

- `cd zorphy && dart test test/golden/archetype_composer_golden_test.dart`
  → `00:05 +9 -1: Some tests failed.`
  - `a generic union DISPATCH root emits its class surface but no codec, patch
    or mock`: expected `not contains('fromWire')`; actual emitted
    `sealed class Box<T> implements ZorphyUnionBase, ZorphyBoundedWireEncodable
    { … static ZorphyBoundaryResult<Box<T>> fromWire<T>( … return
    Filled.fromWire<T>( … }`.
  - `a generic dispatch child under a non-generic root still satisfies toWire on
    its concrete leaves`: expected `not contains('static
    ZorphyBoundaryResult<Box<T>>')`; actual `sealed class Box<T> extends Node …
    static ZorphyBoundaryResult<Box<T>> fromWire<T>( …`.

**GREEN step.** Test-only: `archetype_composer_golden_test.dart` re-points both
guards at the #1060 contract and keeps the patch/mock fail-closed assertions.

**GREEN evidence:**

- `cd zorphy && dart test test/golden/archetype_composer_golden_test.dart`
  → `00:05 +11: All tests passed!`
- `cd zorphy && dart test test/release/wire_capability_matrix_test.dart -n
  "a generic union root dispatches fromWire"` → `00:10 +1: All tests passed!`
  (the runtime proof the guard was obsolete).

---

## Cycle 2 — an inherited generic field is rebound into the leaf's scope

**Behavior.** `$Envelope<T> { T get payload }` with a `$Closed<U>` variant
generates a `Closed<U>` whose `fromWire<U>` decodes `U? _payload` and whose
`toWire` declares `Function(U value, …)? encodeT` — the TYPE follows the leaf's
own spelling, the encoder NAME stays the one the override must keep.

**RED evidence:**

- `cd zorphy && dart test
  test/generation/issue_231_v3_matchers_morphing_test.dart`
  → `00:21 +9 -1: Some tests failed.` — `every composed fixture analyzes clean`,
  actual diagnostics:
  `renamed.zorphy.dart:4463 undefined_class — Undefined class 'T'`,
  `renamed.zorphy.dart:4489 non_type_as_type_argument — The name 'T' isn't a
  type`, `renamed.zorphy.dart:4779 invalid_override — 'Closed.toWire' (… encodeU
  …) isn't a valid override of 'Envelope.toWire' (… encodeT …)`, plus
  `renamed.zorphy.dart:11725 unused_element — '_boundaryAs'`.

**GREEN step.** Two lib changes:

1. `archetype_composer.dart` `_payloads`: an ancestor's field type is rebound
   POSITIONALLY into the receiving node's scope
   (`PolymorphicClassEmitter.substituteTypeParameters`), exactly as
   `_withInheritedFields` already does for the class surface and
   `_superTypeName` does for `Closed<U> extends Envelope<U>`. Without it the
   codec emits `_boundaryAs<T>` inside a method declaring `<U>`.
2. `boundary_codec_emitter.dart`: the `toWire` encoder parameter NAME is
   anchored at the hierarchy root (`_encoderAnchoredNames`), because Dart
   requires an override's named optional parameters to keep the overridden
   method's names; the TYPE still carries the node's own spelling. A
   `local name -> emitted name` map threads the anchored name into the encode
   body so it reads the parameter that actually exists.

**GREEN evidence:**

- `cd zorphy && dart test
  test/generation/issue_231_v3_matchers_morphing_test.dart`
  → `00:19 +10: All tests passed!`

---

## Cycle 3 — a dispatch arm the node cannot name is withheld

**Behavior.** `$Measure<T extends num>` with a `$Narrow<T extends int>` variant
no longer emits `Narrow.fromWire<T>` inside `Measure.fromWire<T extends num>`;
the `narrow` tag falls through to the `BoundaryErr` that names the tags which
WOULD have been accepted.

**RED evidence:**

- `cd zorphy && dart test
  test/generation/issue_231_v3_matchers_morphing_test.dart`
  → `00:21 +9 -1: Some tests failed.` — same test, remaining diagnostic:
  `tight_bound.zorphy.dart:656 type_argument_not_matching_bounds — 'T' doesn't
  conform to the bound 'int' of the type parameter 'T'.`

**GREEN step.** `boundary_codec_emitter.dart` `_canNameAt`: both dispatch arms
(`fromWire` and `toWire`) keep a generic leaf only when the dispatcher's
parameters satisfy the leaf's bounds, via the SAME
`PolymorphicClassEmitter.typeParameterSatisfies` predicate the matcher and
morphing emitters already gate on. The rule is therefore stated once.

**GREEN evidence:**

- `cd zorphy && dart test
  test/generation/issue_231_v3_matchers_morphing_test.dart`
  → `00:19 +10: All tests passed!`

---

## Cycle 4 — the emitted-fixture probe analyzes a PART, not a library

**Behavior.** `issue_972`'s probe package analyzes the author's library plus the
generated fragment as its `part`, so an interface the author declared
(`RegistryNames`, `KeyNames`) resolves where it lives.

**RED evidence:**

- `cd zorphy && dart test
  test/emission/issue_972_computed_getter_test.dart`
  → `Expected: <0> Actual: <3>` · `Analyzing lib, bin...` ·
  `error - lib/collision.dart:7:9 - Classes and mixins can only implement other
  classes and mixins … implements_non_class` ·
  `error - lib/collision.dart:324:61 - … implements_non_class` ·
  `error - lib/computed_key.dart:4:67 - … implements_non_class` ·
  `3 issues found.`

**GREEN step.** Test harness: `_library(name, source, body)` writes the author's
library (its `part` directive repointed) and the composed fragment as
`part of '<name>.dart';` — the layout build_runner produces (#309). The
composed fragment is not a library of its own: since #1067 it re-declares the
plain interfaces the AUTHOR declared, and analyzing it detached from its library
was only ever clean because the emitter did not forward them yet. The fixtures
`_memberCollisionShape` / `_computedKeyShape` are also restored to the canonical
archetype spelling (`abstract class` + getters): a concrete
`class $Account { final String id; }` with no constructor is a
`final_not_initialized` error, invisible while only the fragment was analyzed.

**GREEN evidence:**

- `cd zorphy && dart test
  test/emission/issue_972_computed_getter_test.dart`
  → `00:12 +6: All tests passed!` (including the probe package's
  `dart analyze --fatal-infos lib/ bin/` and the `bin/check.dart` wire run).

---

## Cycle 5 — `issue_223`'s header expectations name the wire capability

**Behavior.** The build_runner fixture's class headers carry
`ZorphyBoundedWireEncodable` (#1041 — the capability is opt-in, never a member of
the marker), so `sealed class Notification implements ZorphyEntityBase<String>,
ZorphyBoundedWireEncodable {` is 89 characters and is emitted across two lines.

**RED evidence:**

- `cd zorphy && dart test
  test/generation/issue_223_v3_archetypes_e2e_test.dart`
  → `00:02 +10 -4: Some tests failed.` — `@ZorphyEntity: sealed root + final
  leaf + inherited principalKey` (expected `contains('sealed class Notification
  implements ZorphyEntityBase<String>')`, actual
  `'sealed class Notification\n    implements ZorphyEntityBase<String>,
  ZorphyBoundedWireEncodable {\n'`), `@ZorphyIntent: intent envelope with digest
  and replaySafe`, `@ZorphyUnion: union root + synthetic variant leaves`,
  `a standalone entity gets a single ZorphyPatch-implementing patch`.

**GREEN step.** Test-only: `_unwrapped(v3)` collapses runs of whitespace, so a
`contains` on a class header pins its CONTENT and stays silent about where the
formatter broke it; each widened expectation now also names the wire capability.
Purely additive — no assertion is removed or skipped, and
`the generated v3 part compiles standalone` (the real compile gate) was already
green and stays green.

**GREEN evidence:**

- `cd zorphy && dart test
  test/generation/issue_223_v3_archetypes_e2e_test.dart`
  → `00:02 +14: All tests passed!`
- `cd zorphy && dart test -j 2 -r expanded
  test/golden/archetype_composer_golden_test.dart
  test/emission/archetype_composer_test.dart
  test/emission/boundary_codec_emitter_test.dart
  test/emission/generic_boundary_codec_test.dart
  test/golden/boundary_codec_golden_test.dart
  test/generation/issue_231_v3_matchers_morphing_test.dart
  test/generation/issue_223_v3_archetypes_e2e_test.dart
  test/emission/issue_972_computed_getter_test.dart
  test/release/wire_capability_matrix_test.dart`
  → `00:43 +109: All tests passed!`
- `dart analyze lib/ test/golden/archetype_composer_golden_test.dart
  test/emission/issue_972_computed_getter_test.dart
  test/generation/issue_223_v3_archetypes_e2e_test.dart` → No issues found.

---

## Cycle 6 (follow-up to #1082) — a Set<T> element forwards the caller's encoder

**Behavior.** `_wireExpression`'s `_Shape.set` arm passed `encoderNames` to
`_encodeElement` without `encoders`, so a `Set<T>` element of a type parameter
ignored the caller's `encodeT` while the same `T` in a `List<T>` element or a
`Map` value used it. The set comparator is null for a type-parameter element,
so no sort ever sees the encoded value; forwarding the encoder is safe and
makes the three collection shapes agree.

**RED evidence:**

- `cd zorphy && dart test test/emission/boundary_codec_emitter_test.dart -N "Set<T> element honors"`
  → `00:12 +0 -1: Some tests failed.` — `Expected: [{encoded: 1}] Actual: [1]`
  (`a Set<T> element must honor the same encoder as a List<T>`).

**GREEN step.** The Set arm now passes `encoders: encoders` beside
`encoderNames: encoderNames`.

## Cycle 7 (characterization) — a withheld variant does not round-trip

`_canNameAt` withholds a tighter-bound variant's dispatch arm at the
dispatcher's parameters (`Narrow<T extends int>` under `Measure<T extends num>`).
On DECODE that is a `BoundaryErr` naming the tags that would have been
accepted; on ENCODE there is no error arm, so the leaf still stamps its own tag
while the dispatch body's runtime-type fallback is what a withheld value would
reach. A test pins `Measure<num>.fromWire(Narrow<int>(5).toWire())` as an error,
and the `_canNameAt` doc now separates the two directions instead of claiming
one shared `BoundaryErr` path.

`archetype_composer_test.dart` pins the `_payloads` positional rebinding: an
`Envelope<T>` payload inherited by `Closed<U>` composes as `U` in both codec
directions (`fromWire<U>` / `encodeT: Function(U …)`), never the declaring
scope's `T`.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart test/emission/archetype_composer_test.dart`
  → `00:36 +16: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart test/emission/archetype_composer_test.dart test/emission/generic_boundary_codec_test.dart test/golden/archetype_composer_golden_test.dart test/golden/boundary_codec_golden_test.dart`
  → `00:40 +69: All tests passed!`
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart`
  → `00:28 +13: All tests passed!`
- `cd zorphy && dart analyze lib/src/emission/boundary_codec_emitter.dart lib/src/emission/archetype_composer.dart test/emission/boundary_codec_emitter_test.dart test/emission/archetype_composer_test.dart`
  → No issues found.
