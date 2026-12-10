---
feature: 844-intent-descriptor
branch: feat/issue-844
stack: dart
test_command: "cd zorphy && dart test test/emission/intent_descriptor_test.dart"
full_suite_command: "cd zorphy && dart test -j 2"
analyzer_command: "cd zorphy && dart analyze lib/src/emitters/intent_emitter.dart lib/src/parser/archetype_parser.dart lib/src/parser/hierarchy_resolver.dart lib/src/parser/polymorphic_ir.dart test/emission/intent_descriptor_test.dart test/release/intent_identity_runtime_type_test.dart test/release/wire_capability_matrix_test.dart"
status: done
---

# Test List — 844: generated `ZorphyIntentDescriptor`

Every behavior traced to a requirement (FR) or acceptance criterion (AC) in
`spec.md`. States: `pending → red → green → refactored`. Evidence per cycle
lives in `tdd/cycle-log.md` (append-only).

## Outer (acceptance) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| A1 | Every intent node — sealed root, abstract intermediate, concrete leaf, standalone — carries `static const ZorphyIntentDescriptor<X> descriptor` and a `_XDescriptor` implementation class; a payload `descriptor` moves the registry to `intentDescriptor`, and both names taken emits neither | AC-1, FR-1 | green |
| A2 | A payload field named `descriptor` moves the registry to `intentDescriptor` (a static and an instance member may not share a name) | AC-1 | green |
| A3 | IR resolves `intentName` from `@ZorphyIntent(name:)`, defaulting to the generated class name, and leaves non-intent archetypes null | AC-1, FR-3 | green |
| A4 | Runtime: `descriptor.intentName` / `.replaySafe` / `.discriminator` read the annotation's decision on every node (root baseline, leaf override, declared name) | AC-1, FR-3, FR-4, FR-5 | green |
| A5 | Runtime: `descriptor.fromWire` and the static `fromWire` agree on one payload; both answer `BoundaryErr` for an unknown discriminator at a dispatch node (a concrete leaf validates payload fields only) | AC-2, FR-6 | green |
| A6 | The shared example fixture covers both replay decisions (`InspectProductIntent` safe; `CartIntent` root unsafe with one safe and one unsafe leaf) and emits a descriptor on each | AC-4 | green |
| A7 | Wire matrix carries an intent-descriptor row proving one payload behind two decode seams | AC-2, FR-6 | green |
| A8 | No identity source calls `runtimeType.toString()`; the emitted `intentName` is a literal from the IR | AC-3, FR-7 | green |
| A9 | The emitted intent surface contains no `runtimeType.toString()` | AC-3, FR-7 | green |

## Inner (unit) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| U1 | `ZorphyIntent(name:)` is optional and defaults to null (the class name) | FR-3 | green |
| U2 | The archetype constructor allowlist pins `name` on `ZorphyIntent` only | FR-3 | green |
| U3 | `toWire()` still writes the snake_case discriminator value, so no existing wire payload moves while the identity name changes | FR-5 | green |
| U4 | `zorphy_intent_descriptor.dart` sweeps clean (1 mutant, 0 survived) | AC-4 | green |
