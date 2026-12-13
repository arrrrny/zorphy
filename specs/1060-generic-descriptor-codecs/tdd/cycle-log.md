# TDD Cycle Log — Issue #1060 (ZRP-38-01b)

Append-only evidence for the generic dispatch codec in
`zorphy/lib/src/emission/boundary_codec_emitter.dart` +
`zorphy/lib/src/emission/archetype_composer.dart`, and the `ZORPHY_W002`
diagnostic in `zorphy/lib/src/cli/services/project_validator.dart`.

## Cycle 1 — RED: the generic union root had no dispatch cases

**Test-first step.** The matrix probe composes a `@ZorphyUnion` root
`AsyncSlice<T>` with two generic leaves and asserts the root's
`fromWire<String>` decodes a leaf and round-trips `toWire`.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart --plain-name "generic union honors the matrix"`
  → `Bad state: FAILED: the generic root dispatch decodes its leaf`
  → `decode failure: /kind String (one of: ) String ("slice_data")`
  → the dispatch enumeration pruned every generic leaf, so the switch had no
    `case` at all and every tag fell through to the error.

## Cycle 2 — RED: routing a generic leaf from a NON-generic root broke the intent dispatch

Generalizing `leavesOf` made the intent root's static dispatch (which is not
generic and therefore has no decoders) call `BoxIntent.fromWire(raw)` without
its required decoder:

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart --plain-name "descriptor.fromWire agrees with the static fromWire"`
  → `.dart_tool/zorphy_844_intent_descriptor.../program.dart:82:36: Error: Too few positional arguments: 2 required, 1 given.`

## Cycle 3 — GREEN

- The codec walk yields generic dispatch nodes; `fromWire`/`toWire` re-declare
  the type parameters for any generic node; a generic dispatch forwards its
  decoders/encoders positionally to the instantiated leaf; and a generic leaf
  is routed from a non-generic dispatch only when the dispatch is generic
  (preserving the intent behavior exactly).

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart`
  → `00:22 +13: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart test/emission/generic_boundary_codec_test.dart test/emission/archetype_composer_test.dart test/generation/generic_boundary_codec_test.dart test/runtime/entity_descriptor_generator_test.dart test/emission/entity_descriptor_generator_test.dart test/cli/services/project_validator_test.dart test/runtime/project_validator_test.dart test/validate_test.dart test/runtime/intent_emitter_evaluated_test.dart`
  → `00:52 +252: All tests passed!`

## Cycle 4 — the touched slice

- `cd zorphy && dart format lib/src/emission/boundary_codec_emitter.dart lib/src/emission/archetype_composer.dart lib/src/cli/services/project_validator.dart test/release/wire_capability_matrix_test.dart test/support/project_validator_test_suite.dart`
  → `Formatted 5 files (0 changed)`
- `cd zorphy && dart analyze --fatal-infos <the same paths>`
  → `No issues found!`

The full suite is deferred to the merge gate (brief §5).

## Cycle 5 — RED: review findings on positional forwarding and non-generic dispatch

Two review findings on #1072, pinned by new golden tests in
`zorphy/test/golden/boundary_codec_golden_test.dart`
(`golden: generic dispatch compatibility (#1060 review)`):

1. Positional forwarding assumed the leaf's type-parameter list had the
   root's arity: a leaf declaring MORE parameters indexed past the end of the
   root's encoder list.
2. Removing the prune also widened a NON-generic dispatch over a leaf reached
   through a generic intermediate.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/golden/boundary_codec_golden_test.dart --plain-name "generic dispatch compatibility"`
  → `RangeError (length): Invalid value: Only valid value is 0: 1`
    at `BoundaryCodecEmitter._dispatchToWireBody` (the arity case)
  → `Expected: not contains 'case\'empty\':'` but the non-generic root emitted
    `case 'empty': return Empty.fromWire(raw, ...)`

The `ZORPHY_W002` rename (finding: an E code on a warning severity) is pinned
by the validator suite:

- `cd zorphy && dart test -j 2 test/cli/services/project_validator_test.dart --plain-name "generic"`
  → `Bad state: No element` (no finding carries `ZORPHY_W002`)

## Cycle 6 — GREEN

- `_dispatchFromWireBody` / `_dispatchToWireBody` route a generic leaf only
  when `_positionallyCompatible` holds (same arity; every leaf bound absent or
  equal to the root's at that position), and a non-generic dispatch walks with
  `_LeafWalk.pruneGenericIntermediates` so it stays byte-identical to
  pre-#1060.
- `satisfyPrunedGenerics` / `satisfyWire` are removed: `_walkCodec` yields
  every node, so the early return made them unreachable dead code.
- The stale `_walkCodec` / `leavesOf` doc comments describe the new contract.
- `ZORPHY_E009` became `ZORPHY_W002` (a warning uses a W code, like
  `ZORPHY_W001`).

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/golden/boundary_codec_golden_test.dart test/emission/generic_boundary_codec_test.dart test/emission/archetype_composer_test.dart test/cli/services/project_validator_test.dart test/release/wire_capability_matrix_test.dart`
  → `00:26 +151: All tests passed!`
- `cd zorphy && dart format` on the touched paths → `0 changed`
- `cd zorphy && dart analyze --fatal-infos` on the touched paths → `No issues found!`
