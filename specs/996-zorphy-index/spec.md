# Spec 996 — `@ZorphyIndex`: declared indexes on the descriptor

Issue: arrrrny/zorphy#996 (part of #847; the undelivered index items of #845).

## Requirement

An entity declares its indexes; the generated descriptor exposes them so a store
can maintain them and a query planner can choose one.

1. **Annotation.** Repeatable class annotation on `@ZorphyEntity`:
   `@ZorphyIndex(#price)` and `@ZorphyIndex([#sellerId, #sku], unique: true)`.
   Components are ordered; `unique` defaults to `false`; `name` overrides the
   default member name (the camel-joined component names).
2. **Contract.** `ZorphyIndex<T> { String name; List<ZorphyField<T, Object?>> fields; bool unique; }`
   in `zorphy_annotation`, and `List<ZorphyIndex<T>> get indexes` on
   `ZorphyEntityDescriptor`.
3. **Emission.** One `<Entity>Indexes` class with a constant per declared
   index, plus the descriptor's `indexes` getter, in declaration order.
4. **Validation.** `zorphy validate` errors on an index naming an undeclared
   field, on an empty index, on a repeated component, and on an index declared
   below the entity root (`ZORPHY_E007`), and warns, with a fix hint, on an
   `equals` query no index covers (`ZORPHY_W001`). An identity component is
   covered by definition, and a composite index covers only its leading
   component.
5. **Mocks.** A `unique` index seeds its `int`/`num`/`double` components
   linearly in the seed so distinct seeds yield distinct tuples; a `bool` or
   enum component keeps its natural cycle, a `String` component interpolates
   the seed, and a mock hint on a unique component is ignored.
6. **Wire.** Unchanged: indexes are declarations, not data.

## Design notes

- The annotation and the runtime generic share ONE name because Dart has one
  namespace per library and both are reached through the single
  `package:zorphy_annotation/zorphy_annotation.dart` import. `ZorphyIndex<T>`
  carries the annotation's raw `declared` symbols in one const constructor
  (`ZorphyIndex(#price)`) and the resolved runtime fields in `ZorphyIndex<T>.define`.
- `<Entity>Indexes` fields are compile-time constants: component fields are
  emitted as `ZorphyField` constants over static tear-off helpers, so the index
  constants are `const` (an inline closure would not be).
- The generator's resolver rejects an index over an unknown or repeated
  component (`ZORPHY_E007`) before emission; the CLI validator reports the same
  class of problem in hand-written sources.

## Out of scope (named)

- The joint planner test with `arrrrny/zuraffa_core#236` (a downstream repo, not
  runnable here; the descriptor surface it consumes is this PR's deliverable).
- Full mutation sweep of the touched files: the emitter is adapter-excluded, and
  the remaining files are covered by their slice tests (deferred to the merge
  gate).
