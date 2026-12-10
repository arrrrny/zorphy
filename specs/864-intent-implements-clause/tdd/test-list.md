---
feature: 864-intent-implements-clause
branch: fix/issue-864
stack: dart
test_command: "cd zorphy && dart test test/emitters/intent_emitter_test.dart test/parser/polymorphic_ir_test.dart test/runtime/polymorphic_ir_evaluated_test.dart"
full_suite_command: "cd zorphy && dart test -j 2"
analyzer_command: "cd zorphy && dart analyze lib/src/emitters/intent_emitter.dart lib/src/parser/polymorphic_ir.dart lib/src/parser/hierarchy_resolver.dart test/emitters/intent_emitter_test.dart test/parser/polymorphic_ir_test.dart"
status: done
---

# Test List — 864: `ZorphyIntent` keeps the declaration's `implements` clause

The issue body is the plan (no `.specify/bugs/` assessment artifact exists for
this issue). RED→GREEN evidence per cycle lives in `tdd/cycle-log.md`, and the
cycle numbers below are that log's. States:
`pending → red → green → refactored`.

## Outer (acceptance) behaviors

| ID | Behavior | Traces to | Cycle | State |
|----|----------|-----------|-------|-------|
| A1 | A declaration's `implements` clause reaches the generated intent: `class LoadPriceIntent implements ZorphyIntentBase, KernelContract` | issue body | 1–2 | green |
| A2 | A prefixed interface keeps the author's import prefix (`k.KernelContract`), so the emitted file compiles | review finding | 3 | green |
| A3 | A generic marker interface naming the declaration's type parameter is kept and the node's type parameters are emitted (`class BoxIntent<T> implements ZorphyIntentBase, Marker<T>`) | review finding | 3 | green |
| A4 | A generic interface naming the declaration's type parameter **and** declaring members is dropped with `ZORPHY_E006`, because the emitted class cannot satisfy it without changing the author's surface | review finding | 3 | green |
| A5 | A library whose source cannot be read falls back to `getDisplayString()` instead of failing the emission | review finding | 3 | green |
| A6 | `ZorphyNodeIr.copyWith` exposes `declaredInterfaces`, so the resolved clause is part of the IR's public surface | review finding | 3 | green |

## Inner (unit) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| U1 | `zorphy/test/emitters/intent_emitter_test.dart` resolves real analyzer elements, emits the intent surface and runs the emitted program, so nominal conformance is proven by execution rather than by grepping the text | A1–A5 | green |
| U2 | `zorphy/test/parser/polymorphic_ir_test.dart` asserts `declaredInterfaces` parsing, including the prefix-preserving pairing of source text with resolved elements | A2, A5, A6 | green |
| U3 | The no-regression slice (`polymorphic_intent_digest`, `intent_wire_boundary`, `hierarchy_resolver_evaluated`, `archetype_composer_golden`) stays green | regression | green |

## Notes

- The full suite is deferred to the merge gate by design (forklift#1184); the
  cycle log records the targeted and no-regression runs it did execute.

## Mutation survivor round (shard 2, 10 undetected → 0)

| ID | Behavior | Test | State |
|----|----------|------|-------|
| M1 | A Zorphy-annotated interface in the implements clause is skipped rather than listed (lines 482/483) | `zorphy/test/parser/declared_interfaces_survivors_test.dart` (`an interface that is itself a Zorphy archetype is not emitted`) | green |
| M2 | The E006 drop is an intent-only rule: a value archetype keeps a generic member-declaring interface (line 489) | same file (`a NON-intent archetype keeps a generic member-declaring interface`) | green |
| M3 | A type parameter nested in a type argument is found, so `Holder<List<T>>` is dropped with E006 (line 555) | same file (`a type parameter nested in a type argument is found`) | green |
| M4 | Members alone are not the trigger — an interface naming no own type parameter is kept (line 491, both halves) | same file (`an interface with members that names no own type parameter is kept`) | green |
| M5 | `Object`'s members are not the declaration's members, so a marker stays (line 581) | same file (`a marker interface stays even though Object declares members`) | green |
| M6 | The unit scan finds the declaration even when it is not the unit's first, preserving the source spelling (line 530) | same file (`the source spelling survives when the unit declares other classes`) | green |
