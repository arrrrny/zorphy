import 'package:test/test.dart';
import 'package:zorphy/src/merge/ast_diff.dart';
import 'package:zorphy/src/merge/merge_types.dart';

// Row 985 (specs/985-mutation-ratchet-survivors): pins every surviving mutant
// from the promoted batch sweep of lib/src/merge/ast_diff.dart.
//
// L39/L70 the removed/added declaration branches: a removed declaration is
// reported and a genuinely new one is added.
// L94 the header entry's description: `imports/comments` -> `imports*comments`
// must be observable, so the exact text is asserted.
// L115 the unclassified-span entry's description: `top-level` -> `top+level`
// must be observable, so the exact text is asserted.

void main() {
  group('declaration entries (L39, L70)', () {
    test('reports a removed declaration', () {
      final entries = AstDiff.diff(
        existingSource: 'class Foo {}\n\nextension FooX on Foo {}\n',
        generatedSource: 'class Foo {}\n',
      );
      expect(
        entries.any(
          (entry) =>
              entry.type == DiffType.removed &&
              entry.description.contains('FooX'),
        ),
        isTrue,
      );
    });

    test('reports an added declaration', () {
      final entries = AstDiff.diff(
        existingSource: 'class Foo {}\n',
        generatedSource: 'class Foo {}\n\nextension FooX on Foo {}\n',
      );
      expect(
        entries.any(
          (entry) =>
              entry.type == DiffType.added &&
              entry.description.contains('FooX'),
        ),
        isTrue,
      );
    });
  });

  group('DiffEntry descriptions (L94, L115)', () {
    test('a header change is reported as the file header', () {
      final entries = AstDiff.diff(
        existingSource: "import 'dart:math';\n\nclass A {}\n",
        generatedSource: "import 'dart:async';\n\nclass A {}\n",
      );
      expect(
        entries.map((entry) => entry.description),
        contains('Modified: file header (imports/comments)'),
      );
    });

    test('a top-level source change outside declarations is named exactly', () {
      final entries = AstDiff.diff(
        existingSource: 'class A {}\nconst schemaVersion = 1;\n',
        generatedSource: 'class A {}\nconst schemaVersion = 2;\n',
      );
      expect(
        entries.map((entry) => entry.description),
        contains('Modified: top-level source outside declarations'),
      );
    });
  });
}
