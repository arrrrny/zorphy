import 'package:test/test.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

/// Row 54 survivor kill set: the v2 annotation-name recognizer and the
/// trust-boundary TODO line-start computation (specs/440).
void main() {
  group('zorphy annotation names (L272)', () {
    test('@Zorphy class is recognized', () {
      expect(V3Codemod.zorphyTypesIn('@Zorphy\nclass \$A {}\n'), contains('A'));
    });

    test('@Zorphy2 class is recognized', () {
      expect(
        V3Codemod.zorphyTypesIn('@Zorphy2\nclass \$B {}\n'),
        contains('B'),
      );
    });

    test('@ZorphySealed class is recognized', () {
      expect(
        V3Codemod.zorphyTypesIn('@ZorphySealed\nclass \$C {}\n'),
        contains('C'),
      );
    });

    test('an unrelated annotation is not recognized', () {
      expect(V3Codemod.zorphyTypesIn('@Other\nclass \$D {}\n'), isEmpty);
    });
  });

  group('trust-boundary TODO line start (L496)', () {
    test('TODO anchors to the call line in a multi-line body', () {
      const source = '''
@Zorphy()
abstract class \$User {
  final String id;
}

User decode(Map a) {
  final helper = 1;
  final x = User.fromJson(a);
  return x;
}
''';
      final types = V3Codemod.zorphyTypesIn(source);
      final out = V3Codemod(knownTypes: types).transform(source);
      final todoLine = out
          .split('\n')
          .firstWhere((line) => line.contains('TODO(trust-boundary)'));
      expect(todoLine, startsWith('  // TODO(trust-boundary)'));
      expect(out, contains('User.fromWire(a)'));
    });

    test('leading blank line does not shift the TODO off the call line', () {
      const source = '''
@Zorphy()
abstract class \$User {
  final String id;
}

User decode(Map a) => User.fromJson(a);
''';
      final types = V3Codemod.zorphyTypesIn(source);
      final out = V3Codemod(knownTypes: types).transform(source);
      final lines = out.split('\n');
      final todoIdx = lines.indexWhere(
        (line) => line.contains('TODO(trust-boundary)'),
      );
      final callIdx = lines.indexWhere(
        (line) => line.contains('User.fromWire'),
      );
      final classIdx = lines.indexWhere((line) => line.contains('@Zorphy'));
      expect(todoIdx, greaterThanOrEqualTo(0));
      // The TODO is anchored at the call's line (just above it), never
      // shifted to the file top (the `<= 0` line-start boundary).
      expect(todoIdx, greaterThan(classIdx));
      expect(callIdx, todoIdx + 1);
    });
  });
}
