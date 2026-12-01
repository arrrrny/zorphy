// Supplement kill-set for row 65 (specs/440): the five survivors of the
// r6571 focused sweep over lib/src/cli/services/field_normalizer.dart
// (lines :23 substring ±, :29 regex `.+`→`.*`, :36 isContainerType negation,
// :68 substring arg swap / +1). All drive FieldNormalizer.normalize directly;
// no process spawns.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/field_normalizer.dart';

void main() {
  late Directory root;
  late FieldNormalizer normalizer;

  setUp(() {
    root = Directory.systemTemp.createTempSync('r65b_');
    normalizer = FieldNormalizer(baseOutputDir: root.path);
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  group('nullable strip + generic gate', () {
    test(':23 substring(-1) pin — nullable entity type keeps ?', () {
      // Mutant length+1 throws RangeError; original yields $Customer?.
      expect(normalizer.normalize(r'$Customer?'), r'$Customer?');
      expect(normalizer.normalize('Customer?'), r'$Customer?');
    });

    test(':23 nullable container strips exactly the trailing ?', () {
      expect(
        normalizer.normalize('List<Customer>?'),
        r'List<$Customer>?',
      );
    });

    test(':29 regex `.+` pin — empty angle args are not a generic match', () {
      // Mutant `<.*>` matches `Foo<>` and prefixes it; original regex
      // requires at least one inner char, so the type passes through.
      expect(normalizer.normalize('Customer<>'), 'Customer<>');
    });
  });

  group('container gate :36 and _normalizeGenerics :68', () {
    test('primitive container recurses into its args', () {
      // Kills both :68 mutants (substring arg swap and +1 overrun throw)
      // and the false side of the :36 negation.
      expect(
        normalizer.normalize('List<Customer>'),
        r'List<$Customer>',
      );
      expect(
        normalizer.normalize('Map<String, Customer>'),
        r'Map<String, $Customer>',
      );
    });

    test('non-container primitive with generics passes through', () {
      // Kills the :36 `&&`→negated-predicate mutant: under the mutant the
      // branch runs for String<Foo> and emits String<$Foo>.
      expect(normalizer.normalize('String<Foo>'), 'String<Foo>');
      expect(normalizer.normalize('DateTime<Foo>'), 'DateTime<Foo>');
    });
  });
}
