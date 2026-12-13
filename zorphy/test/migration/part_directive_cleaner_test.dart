// Trap 11 (arrrrny/zorphy#1019, arrrrny/zuraffa#2433): the cleaner must decide
// `.g.dart` ownership from the AST, never by blind replacement.
//
//  - a file with no Zorphy archetype keeps its `.g.dart` part;
//  - a pure-Zorphy file's `.g.dart` part is REWRITTEN to `.zorphy.dart`;
//  - a Zorphy file that also carries `@JsonSerializable` / `@riverpod` /
//    `@freezed` / `@RealmModel` KEEPS `.g.dart` and gains `.zorphy.dart`;
//  - a file that already declares a `.zorphy.dart` part is left alone.

import 'package:test/test.dart';
import 'package:zorphy/src/migration/part_directive_cleaner.dart';

PartDirectiveCleanResult clean(String source, {String? libraryFileName}) =>
    PartDirectiveCleaner.clean(
      PartDirectiveCleanArg(source: source, libraryFileName: libraryFileName),
    );

const _zorphyEntity = r'''
@ZorphyEntity(principalKey: #id)
abstract class $Product {
  String get id;
}
''';

const _jsonDto = r'''
@JsonSerializable()
class Dto {
  final int value;
}
''';

int _parts(String source) =>
    RegExp(r'^part ', multiLine: true).allMatches(source).length;

int _zorphyParts(String source) => RegExp(
  r"^part '[^']*\.zorphy\.dart';",
  multiLine: true,
).allMatches(source).length;

void main() {
  group('Zorphy claims .zorphy.dart only (#1019, Trap 11)', () {
    test('a file with no Zorphy archetype keeps its .g.dart part', () {
      const source = "part 'other.g.dart';\n$_jsonDto";
      final result = clean(source, libraryFileName: 'other.dart');
      expect(result.source, source);
      expect(result.removedJsonParts, isEmpty);
      expect(result.changed, isFalse);
    });

    test('a pure-Zorphy .g.dart part is rewritten to .zorphy.dart', () {
      const source = "part 'product.g.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, contains("part 'product.zorphy.dart';"));
      expect(result.source, isNot(contains('.g.dart')));
      expect(result.removedJsonParts, ['product.g.dart']);
      expect(result.restoredZorphyPart, 'product.zorphy.dart');
      expect(result.restoredJsonPart, isNull);
    });

    test(
      'with @JsonSerializable the .zorphy.dart is inserted and .g.dart kept',
      () {
        const source = "part 'product.g.dart';\n$_zorphyEntity\n$_jsonDto";
        final result = clean(source, libraryFileName: 'product.dart');
        expect(result.source, contains("part 'product.zorphy.dart';"));
        expect(result.source, contains("part 'product.g.dart';"));
        expect(_parts(result.source), 2);
        expect(result.restoredJsonPart, 'product.g.dart');
        expect(result.restoredZorphyPart, 'product.zorphy.dart');
      },
    );

    for (final annotation in ['@riverpod', '@freezed', '@RealmModel']) {
      test('$annotation keeps .g.dart beside the inserted .zorphy.dart', () {
        final source =
            "part 'product.g.dart';\n$_zorphyEntity\n$annotation\n"
            'class Other {}';
        final result = clean(source, libraryFileName: 'product.dart');
        expect(result.source, contains("part 'product.zorphy.dart';"));
        expect(result.source, contains("part 'product.g.dart';"));
        expect(_parts(result.source), 2);
      });
    }

    test('an existing .zorphy.dart part leaves .g.dart untouched', () {
      const source =
          "part 'product.zorphy.dart';\npart 'product.g.dart';\n"
          '$_zorphyEntity';
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, source);
      expect(result.changed, isFalse);
    });

    test('a declared .zorphy.dart part blocks the rewrite without a name', () {
      const source =
          "part 'product.zorphy.dart';\npart 'product.g.dart';\n"
          '$_zorphyEntity';
      final result = clean(source);
      expect(result.source, source);
      expect(result.changed, isFalse);
      expect(_zorphyParts(result.source), 1);
    });

    test('a legacy @Zorphy() .g.dart part is rewritten to .zorphy.dart', () {
      const source = "part 'product.g.dart';\n@Zorphy()\nclass Product {}";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, contains("part 'product.zorphy.dart';"));
      expect(result.source, isNot(contains('.g.dart')));
    });

    test('a stale zorphy part is renamed without duplicating .g.dart', () {
      const source =
          "part 'legacy.zorphy.dart';\npart 'legacy.g.dart';\n"
          '$_zorphyEntity';
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.removedZorphyParts, ['legacy.zorphy.dart']);
      expect(result.restoredZorphyPart, 'product.zorphy.dart');
      expect(result.removedJsonParts, isEmpty);
      expect(result.source, contains("part 'product.zorphy.dart';"));
      expect(result.source, contains("part 'legacy.g.dart';"));
    });

    test('without a library name the zorphy part keeps the .g.dart stem', () {
      const source = "part 'legacy.g.dart';\n$_zorphyEntity";
      final result = clean(source);
      expect(result.source, contains("part 'legacy.zorphy.dart';"));
      expect(result.source, isNot(contains("part 'legacy.g.dart';")));
    });

    test('duplicate .g.dart parts collapse to one clean directive', () {
      const source =
          "part 'legacy.g.dart';\npart 'legacy.g.dart';\n"
          '$_zorphyEntity\n$_jsonDto';
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, contains("part 'product.zorphy.dart';"));
      expect(result.source, contains("part 'product.g.dart';"));
      expect(result.source, isNot(contains('legacy')));
      expect(_parts(result.source), 2);
    });

    test('a CRLF trailing newline is consumed as one unit', () {
      const source = "part 'a.g.dart';\r\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'a.dart');
      expect(result.source, contains("part 'a.zorphy.dart';"));
      expect(result.source, isNot(contains("part 'a.g.dart'")));
    });

    test('does not insert a part when the file has no .g.dart', () {
      const source = _zorphyEntity;
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, source);
      expect(result.changed, isFalse);
    });

    test('an unparseable file is returned unchanged', () {
      const source = 'class {';
      final result = clean(source);
      expect(result.changed, isFalse);
      expect(result.source, source);
    });
  });

  group('directive-span edges', () {
    test('an LF newline is consumed with the removed directive', () {
      const source = "part 'a.g.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'a.dart');
      expect(result.source, "\npart 'a.zorphy.dart';$_zorphyEntity");
    });

    test('a lone CR newline is consumed as one unit', () {
      const source = "part 'a.g.dart';\r$_zorphyEntity";
      final result = clean(source, libraryFileName: 'a.dart');
      expect(result.source, "\npart 'a.zorphy.dart';$_zorphyEntity");
      expect(result.source, isNot(contains('\r')));
    });

    test('a trailing comment stops the removal at the semicolon', () {
      const source = "part 'a.g.dart'; // keep me\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'a.dart');
      expect(result.source, contains('// keep me'));
      expect(result.source, isNot(contains("part 'a.g.dart';")));
    });

    test('a library name without .dart leaves stale zorphy parts alone', () {
      const source = "part 'legacy.zorphy.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'product');
      expect(result.source, source);
      expect(result.changed, isFalse);
      expect(result.removedZorphyParts, isEmpty);
    });

    test('without a library name the first removed json part is restored', () {
      const source = "part 'legacy.g.dart';\n$_zorphyEntity\n$_jsonDto";
      final result = clean(source);
      expect(result.restoredJsonPart, 'legacy.g.dart');
      expect(result.source, contains("part 'legacy.g.dart';"));
    });

    test('every directive removed restores at the first directive offset', () {
      const source = "part 'legacy.zorphy.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, "\npart 'product.zorphy.dart';$_zorphyEntity");
    });

    test('changed is true when only a stale zorphy part was removed', () {
      const source =
          "part 'legacy.zorphy.dart';\npart 'legacy.g.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.removedZorphyParts, ['legacy.zorphy.dart']);
      expect(result.changed, isTrue);
    });

    test('changed is false for an unchanged result', () {
      const result = PartDirectiveCleanResult.unchanged('x');
      expect(result.changed, isFalse);
      expect(result.removedZorphyParts, isEmpty);
      expect(result.removedJsonParts, isEmpty);
      expect(result.restoredJsonPart, isNull);
      expect(result.restoredZorphyPart, isNull);
    });
  });

  group('cache-independent edges (mutation survivors)', () {
    test('changed reflects each field on its own', () {
      const removedZorphy = PartDirectiveCleanResult(
        's',
        ['a'],
        [],
        null,
        null,
      );
      const removedJson = PartDirectiveCleanResult('s', [], ['b'], null, null);
      const restoredJson = PartDirectiveCleanResult('s', [], [], 'c', null);
      const restoredZorphy = PartDirectiveCleanResult('s', [], [], null, 'd');
      expect(removedZorphy.changed, isTrue);
      expect(removedJson.changed, isTrue);
      expect(restoredJson.changed, isTrue);
      expect(restoredZorphy.changed, isTrue);
    });

    test('a stale zorphy part still blocks the .g.dart rewrite', () {
      const source =
          "part 'legacy.zorphy.dart';\npart 'legacy.g.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.removedJsonParts, isEmpty);
      expect(result.source, contains("part 'legacy.g.dart';"));
    });

    test('a kept zorphy part suppresses the restore with a stale sibling', () {
      const source =
          "part 'product.zorphy.dart';\npart 'legacy.zorphy.dart';\n"
          '$_zorphyEntity';
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.removedZorphyParts, ['legacy.zorphy.dart']);
      expect(result.restoredZorphyPart, isNull);
    });

    test('stale-only zorphy parts restore the library name', () {
      const source = "part 'legacy.zorphy.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.restoredZorphyPart, 'product.zorphy.dart');
    });

    test('the insertion offset subtracts every removal before it', () {
      const source =
          "part 'a.zorphy.dart';\npart 'b.zorphy.dart';\n"
          "part 'product.g.dart';\n$_zorphyEntity";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(
        result.source,
        "part 'product.g.dart';\npart 'product.zorphy.dart';\n$_zorphyEntity",
      );
    });

    test('a directive ending at end of file is removed to EOF', () {
      const source = "part 'product.zorphy.dart';\npart 'legacy.zorphy.dart';";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, "part 'product.zorphy.dart';\n");
    });

    test('a CR at end of file is consumed without reading past it', () {
      const source =
          "part 'product.zorphy.dart';\npart 'legacy.zorphy.dart';\r";
      final result = clean(source, libraryFileName: 'product.dart');
      expect(result.source, "part 'product.zorphy.dart';\n");
    });
  });
}
