# TDD Test List — 1169: named constructors mirrored onto generated value classes

Feature: a `@ZorphyValue` spec's NAMED constructors were silently dropped from
the generated class — only the primary constructor and `fromTrusted` reached
the `.zorphy.dart` part, so `Config.mockFirst()` failed with `Undefined name`.
The mirror reproduces a declaration exactly or not at all. This backfill
records the behavior the shipped implementation asserts.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A named const constructor with an initializer list is mirrored parameter for parameter (names, requiredness, defaults) | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 2 | Documentation, positional parameters, an assert and an initializer transform travel with the declaration | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 3 | A redirect is mirrored only when its target is a constructor the generated class declares (the seam, the mirrored unnamed one, or another mirrored named one), resolved to a fixpoint | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 4 | A redirect the generated target cannot accept is skipped: positional alias to the named seam, const alias to the snapshotting seam, no-arg alias to a parameterized seam, named argument the target lacks | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 5 | A shape the mirror cannot reproduce is skipped, never half-emitted: `super` formal / `super(...)`, non-empty body, `fromTrusted`, colliding member name, default or initializer naming the spec's own static or another archetype's member | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 6 | The mirror is value-archetype-only: an entity named constructor is not mirrored | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 7 | A typed field formal keeps its narrower declared type (`int this.n` over a `num n`) | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 8 | A caller can build the value through both named constructors end to end (analyze + run) | `zorphy/test/emission/issue_1169_named_constructors_test.dart` | DONE |
| 9 | `ZorphyUserParamIr` reads the field-formal / super-formal flags off the element | `zorphy/test/parser/archetype_parser_test.dart` | DONE |
| 10 | `HierarchyResolver` reads named constructors off the element + parsed AST for a value node only | `zorphy/test/parser/hierarchy_resolver/node_reader_test.dart` | DONE |
| 11 | The IR carries the named constructor (name, factory, const, parameters, initializers, redirect target, documentation) | `zorphy/test/parser/polymorphic_ir/user_member_ir_test.dart`, `zorphy/test/parser/polymorphic_ir/node_ir_test.dart` | DONE |

## Not covered by a test, and why

- The union root's factory surface is emitted by the union path
  (`zorphy/test/emission/union_root_factories_and_statics_test.dart`, issue
  #271); no #1169 test asserts that the named-constructor mirror leaves it
  alone, so row 6 claims only the entity half.
- The emitter's field-coverage and name-collision checks need the final member
  set of the generated class; rows 5 and 6 assert their outcomes through the
  emitted source instead of a unit test per private predicate.
