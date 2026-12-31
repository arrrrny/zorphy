// Paired test for zorphy/lib/src/archetype.dart (AGENTS.md §3.9): the source
// path with the leading lib/ and its src/ replaced by test/, _test.dart
// appended. The archetype enum is the closed set every emitter and validator
// switches on, so its exact membership and order are the contract.

import 'package:test/test.dart';
import 'package:zorphy/src/archetype.dart';

void main() {
  group('ZorphyArchetype', () {
    test('lists the five archetypes in declaration order', () {
      expect(ZorphyArchetype.values.map((e) => e.name), [
        'entity',
        'value',
        'union',
        'state',
        'intent',
      ]);
    });

    test('every archetype name is non-empty and lower-case', () {
      for (final archetype in ZorphyArchetype.values) {
        expect(archetype.name, isNotEmpty);
        expect(archetype.name, archetype.name.toLowerCase());
      }
    });

    test(
      'the enum has exactly five values (closed set, no additions silent)',
      () {
        expect(ZorphyArchetype.values, hasLength(5));
      },
    );
  });
}
