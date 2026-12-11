# Issue #996 — `@ZorphyIndex`: TDD cycle log

Feature: a repeatable `@ZorphyIndex` annotation, the `ZorphyIndex<T>` runtime
contract on `ZorphyEntityDescriptor.indexes`, `<Entity>Indexes` emission,
validator diagnostics and unique mock seeding.

Each cycle is RED first (the command and its failure recorded) then GREEN (the
same command after the smallest change that satisfies it). Commands run from the
package directory named in each cycle.

---

## Cycle 1 — the annotation/runtime contract does not exist

`ZorphyIndex<T>` is both the repeatable annotation and the runtime index; the
test first names it before any implementation.

**RED evidence (commands run):**

```
$ dart test test/zorphy_index_test.dart        # zorphy_annotation/
test/zorphy_index_test.dart:20:26: Error: Couldn't find constructor 'ZorphyIndex'.
test/zorphy_index_test.dart:33:21: Error: Couldn't find constructor 'ZorphyIndex'.
dart test test/zorphy_index_test.dart → 00:00 +0 -1: Some tests failed.
```

**GREEN:** the class carries the annotation form (`ZorphyIndex(#id)`,
normalizing a Symbol or ordered `List<Symbol>`) and the runtime form
(`ZorphyIndex<T>.define`).

```
$ dart test test/zorphy_index_test.dart        # zorphy_annotation/
00:00 +4: All tests passed!
```

---

## Cycle 2 — the IR has no index and the descriptor does not expose one

The composer test builds a node declaring two indexes and reads the emitted
descriptor/registry.

**RED evidence (commands run):**

```
$ dart test test/emission/zorphy_index_emission_test.dart   # zorphy/
Error: Method not found: 'ZorphyIndexIr'.
dart test test/emission/zorphy_index_emission_test.dart → 00:00 +0 -1: Some tests failed.
```

**GREEN:** `ZorphyIndexIr` rides the node IR, the parser reads every repeatable
annotation, and the descriptor generator emits `<Entity>Indexes` plus the
`indexes` getter.

```
$ dart test test/emission/zorphy_index_emission_test.dart   # zorphy/
00:01 +4: All tests passed!
```

A composed library with two indexes was also analyzed as a real Dart library
(`dart analyze --no-fatal-warnings` on the emitted source): `No issues found!`,
so the emitted constants are const-valid.

---

## Cycle 3 — `zorphy validate` ignores indexes

The validator must error on an index over an undeclared field and warn, with a
fix hint, on an uncovered `equals` query.

**RED evidence (commands run):**

```
$ dart test test/validate_test.dart            # zorphy/
  Bad state: No element
  test/validate_test.dart 584:41  main.<fn>.<fn>.<fn>
00:02 +17 -2: Some tests failed.
```

**GREEN:** `_checkIndexes` reads the declared components, the entity's fields
(unit-wide, so a sibling implementation class counts) and the `equals` receivers.

```
$ dart test test/validate_test.dart            # zorphy/
00:02 +19: All tests passed!
```

---

## Cycle 4 — a unique index still cycles its integer components

`seed % 97` repeats every 97 seeds, so a unique tuple over two such fields
collides. The mock seeder must seed a unique index's components linearly.

**RED evidence (commands run):**

```
$ dart test test/golden/mock_data_golden_test.dart   # zorphy/
Failing tests:
  @ZorphyIndex unique seeding (issue #996) a unique index seeds its components linearly in the seed
dart test test/golden/mock_data_golden_test.dart → 00:00 +15 -1: Some tests failed.
```

**GREEN:** `_uniqueIndexFields` feeds `_seedValue`, and an int/num/double
component of a unique index drops the modulo.

```
$ dart test test/golden/mock_data_golden_test.dart   # zorphy/
00:00 +16: All tests passed!
```

---

## Verification slices

```
$ dart test test/cli/entity_creator_emission_test.dart   # zorphy/  → +7: All tests passed!
$ dart test test/runtime/archetype_parser_evaluated_test.dart --plain-name "ZorphyIndex"
                                                        # zorphy/  → +1: All tests passed!
$ dart test test/zorphy_entity_descriptor_test.dart      # zorphy_annotation/ → all passed
$ dart analyze <touched paths>                          # both packages → No issues found!
```

The full suite is deferred to the merge gate; the slices above cover every
changed behavior.

---

## Cycle 5 — the review findings on #1005 (fixes round)

The automated review found the index surface narrowing or mis-validating a
declaration in several places: non-Symbol components dropped silently, an
empty index never diagnosed, principal-key names counted as declarations,
repeated components accepted by the validator, reserved-word index names
emitted verbatim, unique-index hints repeating tuples, and subtype indexes
honored by mock seeding but never emitted.

**RED evidence (commands run, with the fix reverted):**

```
$ dart test test/parser/archetype_parser_test.dart --plain-name "ZorphyIndex component reading"
test/parser/archetype_parser_test.dart:138:20: Error: The getter 'malformed' isn't defined for the type 'ZorphyIndexIr'.
  - 'ZorphyIndexIr' is from 'package:zorphy/src/parser/polymorphic_ir.dart'
dart test … → 00:00 +0 -1: Some tests failed.
```

**GREEN:** the parser flags a malformed component instead of dropping it, the
resolver reports E007 for it (and for an empty index, a static-only component,
a repeated component and a subtype declaration), the validator matches only
the entity's `$<Name>` contract and treats identity/leftmost components as
covered, the composer reserves `<Entity>Indexes`, a reserved-word index name is
prefixed, and a unique index ignores hints and propagates through collection
seeds.

```
$ dart test -j 2 test/parser/archetype_parser_test.dart test/parser/hierarchy_resolver_test.dart
    → +17: All tests passed!
$ dart test -j 2 test/emission/zorphy_index_emission_test.dart test/cli/entity_creator_emission_test.dart test/golden/mock_data_golden_test.dart
    → +32: All tests passed!
$ dart test -j 2 test/validate_test.dart test/cli/services/project_validator_test.dart
    → +101: All tests passed!
$ dart test -j 2 test/emission/archetype_composer_test.dart
    → +3: All tests passed!
$ dart test -j 2 test/runtime/archetype_parser_evaluated_test.dart test/runtime/entity_descriptor_evaluated_test.dart \
    test/runtime/entity_descriptor_base_compat_test.dart test/runtime/polymorphic_ir_evaluated_test.dart test/emission/entity_descriptor_test.dart
    → +48: All tests passed!
$ dart analyze <touched paths>   # both packages → No issues found!
```
