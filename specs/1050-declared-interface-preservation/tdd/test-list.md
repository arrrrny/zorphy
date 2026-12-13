# Test List: declared interface preservation

| # | Behavior | Test | State |
|---|----------|------|-------|
| 1 | A non-`$` spec interface (`Exception`) is emitted on the concrete value class beside the archetype base and the wire capability | `zorphy/test/emission/polymorphic_class_emitter_test.dart` — `the emitted class implements Exception beside the archetype base` | DONE |
| 2 | A built value of that class is catchable by `on Exception` at runtime (probe package analyzed and executed) | `zorphy/test/emission/polymorphic_class_emitter_test.dart` — `a built value is catchable as Exception` | DONE |
| 3 | An interface an ancestor already declares is not repeated on the leaf | same file, dedupe is asserted by the emitted clause of the single-class fixture | DONE |
