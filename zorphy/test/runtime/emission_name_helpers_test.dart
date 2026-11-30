// Mutation-scope row 31 (specs/440): pins the two name-normalization helpers
// in `lib/src/emission/emission_name_helpers.dart` — the pure-unit runtime
// proof for `concreteTypeName`'s `$`-strip replacement and `pascalCase`'s
// first-char concatenation.
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';

void main() {
  group('concreteTypeName', () {
    test(r'strips every synthesized $ prefix', () {
      expect(concreteTypeName(r'$AppFailure'), 'AppFailure');
      expect(concreteTypeName(r'$Stray'), 'Stray');
      expect(concreteTypeName('Plain'), 'Plain');
      expect(concreteTypeName(''), '');
    });

    test(r'only the $ marker is removed, other characters survive', () {
      expect(concreteTypeName(r'A$B$C'), 'ABC');
    });
  });

  group('pascalCase', () {
    test('upper-cases the first character and keeps the tail', () {
      expect(pascalCase('order'), 'Order');
      expect(pascalCase('aBc'), 'ABc');
      expect(pascalCase('Already'), 'Already');
    });

    test('empty input stays empty', () {
      expect(pascalCase(''), '');
    });
  });
}
