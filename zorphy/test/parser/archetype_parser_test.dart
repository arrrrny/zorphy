// Paired test for lib/src/parser/archetype_parser.dart: the field-level
// annotation checkers are the ONE place the parser inspects annotation
// objects, so each checker must match the real annotation element from the
// annotation package it names.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/archetype_parser.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [source] and hands back the library element.
Future<LibraryElement> _resolve(String source) async {
  final root = Directory('test/.archetype_parser_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() => fixture.deleteSync(recursive: true));
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final element = resolved.element;
  await collection.dispose();
  return element;
}

ClassElement _class(LibraryElement library, String name) =>
    library.classes.singleWhere((c) => c.name == name);

void main() {
  group('field-level annotation checkers (zorphy#969)', () {
    late LibraryElement library;

    setUpAll(() async {
      library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$CookieRecord {
  @ZorphyRedacted()
  String get value;
}

@ZorphyValue()
class \$Credential {
  @ZorphyRedacted()
  final String password = '';

  const \$Credential();
}

@ZorphyValue()
abstract class \$PlainRecord {
  String get visible;
}
''',
      );
    });

    test('matches the annotation on an abstract getter', () {
      final getter = _class(library, r'$CookieRecord').getters.single;
      expect(zorphyRedactedChecker.hasAnnotationOf(getter), isTrue);
    });

    test('matches the annotation on a real field', () {
      final field = _class(library, r'$Credential').fields.first;
      expect(zorphyRedactedChecker.hasAnnotationOf(field), isTrue);
    });

    test('does not match an unannotated declaration', () {
      final getter = _class(library, r'$PlainRecord').getters.single;
      expect(zorphyRedactedChecker.hasAnnotationOf(getter), isFalse);
    });
  });
}
