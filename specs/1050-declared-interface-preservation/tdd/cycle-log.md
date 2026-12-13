# TDD Cycle Log: declared interface preservation

## Cycle 1 — a non-`$` declared interface survives on the concrete class

**Behavior.** `@ZorphyValue() final class $PluginFailure implements Exception`
generates a concrete class that still implements `Exception`, and a built value
is catchable by `on Exception`.

**RED evidence:**

- `cd zorphy && dart test test/emission/polymorphic_class_emitter_test.dart
  --plain-name "the emitted class implements Exception beside the archetype base"`
  → `00:04 +0 -1: Some tests failed.`
  - expected clause containing
    `implements ZorphyValueBase, ZorphyBoundedWireEncodable, Exception`;
    actual emitted class head was
    `final class PluginFailure implements ZorphyValueBase, ZorphyBoundedWireEncodable {`
    (the spec's `implements Exception` was dropped).

**GREEN step.** `polymorphic_class_emitter.dart` `_classSpec`: after the
archetype-base and wire-capability clauses, re-declare
`node.declaredInterfaces` with `refer(...)`, skipping any name an ancestor
already declares (the intent emitter's #864 `taken` dedupe, applied to
value/entity classes).

**GREEN evidence:**

- `cd zorphy && dart test test/emission/polymorphic_class_emitter_test.dart
  --plain-name "a non-\$ declared interface survives on the concrete class"`
  → `00:10 +2: All tests passed!` (the source assertion, plus a probe package
  that runs `dart analyze --fatal-infos` and executes `on Exception` over a
  built `PluginFailure`).
- `cd zorphy && dart test test/emission/polymorphic_class_emitter_test.dart
  test/parser/declared_interfaces_survivors_test.dart
  test/parser/hierarchy_resolver_interfaces_test.dart`
  → `00:48 +27: All tests passed!`
- `dart analyze --fatal-infos lib/src/emission/polymorphic_class_emitter.dart
  test/emission/polymorphic_class_emitter_test.dart` → No issues found.

## Cycle 2 — a leaf does not repeat an interface its root declares

**Behavior.** When both `$BaseError` and `$ChildError extends $BaseError`
declare `implements Exception`, only the sealed root carries the clause; the
leaf inherits it through `extends BaseError`.

**RED waiver (2026-12-13):** the ancestor dedupe landed with Cycle 1's code;
the test was added afterwards to pin it, so this cycle has no separate red
phase. The dedupe SEED (Cycle 3) is red→green recorded.

**GREEN evidence:**

- `cd zorphy && dart test test/emission/polymorphic_class_emitter_test.dart
  --plain-name "a leaf does not repeat an interface its root already declares"`
  → `00:15 +1: All tests passed!`

## Cycle 3 — the dedupe set is seeded with the interfaces the emitter adds

**Behavior.** A spec that declares an interface the emitter already adds
(`ZorphyBoundedWireEncodable`) emits it ONCE, and a generic declared interface
(`Comparable<int>`) is re-declared verbatim. Before the fix the class head was
`implements ZorphyValueBase, ZorphyBoundedWireEncodable, Exception,
ZorphyBoundedWireEncodable, Comparable<int>` and Dart rejects it with
`implements_repeated`.

**RED evidence:**

- `cd zorphy && dart test -j 2
  test/emission/polymorphic_class_emitter_test.dart --plain-name "an interface
  the emitter already adds is not repeated"`
  → `00:12 +0 -1: ... [E]`
  - expected clause
    `implementsZorphyValueBase,ZorphyBoundedWireEncodable,Exception,Comparable<int>{`;
    actual head was
    `finalclassDuplicateFailureimplementsZorphyValueBase,ZorphyBoundedWireEncodable,Exception,ZorphyBoundedWireEncodable,Comparable<int>{`
    (the wire capability repeated).

**GREEN step.** `polymorphic_class_emitter.dart` `_classSpec`: seed
`takenInterfaces` with `_archetypeBase(node, fields).symbol!` and
`ZorphyBoundedWireEncodable` beside the ancestors' `declaredInterfaces` — the
same seed the intent emitter takes from `parents` (#864).

**GREEN evidence:**

- `cd zorphy && dart test -j 2
  test/emission/polymorphic_class_emitter_test.dart`
  → `00:44 +17: All tests passed!`
