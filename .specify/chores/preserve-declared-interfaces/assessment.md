# Chore Assessment: Preserve a non-`$` declared interface on the generated class

- **Slug**: preserve-declared-interfaces
- **Created**: 2026-12-13
- **Source**: pasted text (the zuraffa_core Zorphy archetype audit ruling)
- **Verdict**: in scope
- **Size**: small

## Report (summarized)

`HierarchyResolver._declaredInterfaces` already keeps an interface the spec
declares that is NOT itself a Zorphy archetype (`Exception`, `Comparable<int>`)
and stores its source spelling on `ZorphyNodeIr.declaredInterfaces`. Only the
intent emitter consumes that field (#864). The value/entity class emitter
(`PolymorphicClassEmitter._classSpec`) shaped the concrete class from the
archetype base and the wire capability alone, so:

```dart
@ZorphyValue()
final class $PluginFailure implements Exception { ... }
```

generated `final class PluginFailure implements ZorphyValueBase,
ZorphyBoundedWireEncodable` with `Exception` silently dropped. A wire-safe
error value modelled this way is then not catchable by `on Exception` even
though the spec says it is.

## Summary

This is a maintenance chore: restore parity with the intent emitter by
re-declaring the spec's plain interfaces on the generated concrete class. It is
not a bug in the kernel sense (nothing throws) and not a feature (no new
capability is added) — the generator already carries the data and only one
emitter ignores it.

## Constitution Check

- **Rule 1 (100% code_builder)**: the fix adds `c.implements.add(refer(...))`
  inside the existing `Class(...)` spec; no string emission.
- **Rule 5 (wire-capability matrix)**: this is not a field-kind behavior, so no
  matrix row is affected.
- **Rule 6/7 (mutation scope)**: `polymorphic_class_emitter.dart` is declared in
  the `mutation_gate.sh` adapter `EXCLUDES`, so the change owes no manifest
  promotion. `hierarchy_resolver.dart` is NOT touched.
- **Rule 9 (paired test)**: the source change updates its pair,
  `test/emission/polymorphic_class_emitter_test.dart`, in this PR.
- **TDD gate**: a `specs/*/tdd/cycle-log.md` RED record is added in the same PR.

## Affected Paths

- `zorphy/lib/src/emission/polymorphic_class_emitter.dart` (`_classSpec`) — the
  emitter that drops the clause.
- `zorphy/test/emission/polymorphic_class_emitter_test.dart` — the paired test.

## Proposed Approach

**Preferred**: after the archetype-base / wire-capability clause is built, walk
`node.declaredInterfaces`, skip any name an ancestor already declares (its
subtypes inherit it), and add the rest with `refer(declared)`. This mirrors the
intent emitter's `taken` dedupe and keeps the emitted text verbatim (source
spelling, import prefixes and type arguments included).

**Verification to run**:

- `cd zorphy && dart test test/emission/polymorphic_class_emitter_test.dart`
  (source assertion plus a probe package that analyzes the emitted library and
  runs `on Exception` over a built value).
- `dart test test/parser/declared_interfaces_survivors_test.dart
  test/parser/hierarchy_resolver_interfaces_test.dart`
- `dart analyze --fatal-infos` on the touched files.

## Risks & Considerations

- An interface naming a type parameter that a leaf does not re-declare would not
  resolve; the existing resolver/IR contract already scopes this the same way
  the intent emitter does, and the probe's `dart analyze --fatal-infos` step
  fails on it.
- Re-declaring an interface an ancestor already implements is legal but noisy,
  hence the ancestor dedupe.

## Open Questions

- None.
