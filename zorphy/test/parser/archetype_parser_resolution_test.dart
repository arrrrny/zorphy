// Mirrored asserting test for `lib/src/parser/archetype_parser_resolution.dart`
// (AGENTS.md §3.9): the union/variant/user-member resolution half moved here
// in the #1344 decomposition as `ArchetypeResolution`, reached through the
// `ArchetypeParser` delegates that keep the public API identical. Each test
// resolves a real fixture with the analyzer and pins the resolution.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/archetype_parser.dart';

Future<LibraryElement> _resolve(String source) async {
  final root = Directory('test/.archetype_parser_resolution_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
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
  group('union/variant resolution (archetype_parser_resolution.dart)', () {
    late LibraryElement library;

    setUpAll(() async {
      library = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'nodes.zorphy.dart';

abstract class \$Base {
  String get id;
}

@ZorphyUnion()
abstract class \$Root extends \$Base {
  factory \$Root.a() = \$A;
  factory \$Root.b() = \$B;
  static String helper() => 'x';
  factory \$Root.bodyFactory() {
    throw UnimplementedError();
  }
}

@ZorphyUnion()
class \$A extends \$Root {
  @override
  String get id => 'a';
}

@ZorphyUnion()
class \$B extends \$Root {
  @override
  String get id => 'b';
}
''');
    });

    test('unionVariants lists the redirecting-factory targets', () {
      final variants = ArchetypeParser.unionVariants(_class(library, r'$Root'));
      expect(variants.map((c) => c.name), containsAll([r'$A', r'$B']));
    });

    test(
      'unionVariantFactories reads name, target and declared parameters',
      () {
        final factories = ArchetypeParser.unionVariantFactories(
          _class(library, r'$Root'),
        );
        expect(factories, hasLength(2));
        final a = factories.firstWhere((f) => f.name == 'a');
        expect(a.variantClassName, r'$A');
        expect(a.hasDeclaredParameters, isTrue);
      },
    );

    test(
      'unionVariantsWithoutFromTrusted drops variants that declare fromTrusted',
      () {
        final variants = ArchetypeParser.unionVariants(
          _class(library, r'$Root'),
        );
        final names = ArchetypeParser.unionVariantsWithoutFromTrusted(variants);
        // Neither $A nor $B declares fromTrusted, so both are kept, keyed by
        // their qualified identity (`libraryUri#ClassName`, #1447) so two
        // libraries declaring the same variant name cannot collide.
        expect(
          names,
          containsAll([
            for (final variant in variants)
              '${variant.library.uri}#${variant.name}',
          ]),
        );
      },
    );
  });
}
