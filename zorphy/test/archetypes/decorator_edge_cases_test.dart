// Decorator edge cases for the five v3 archetypes (pre-release hardening).
//
// `test/archetypes/archetypes_test.dart` pins the annotation VALUE objects;
// `test/parser/polymorphic_ir_test.dart` pins the happy paths and E001..E003.
// This file forces the corners a consumer can actually write: archetype arity
// (the constitution's "exactly one archetype"), the E001 principalKey
// boundaries, discriminator inheritance/collision, E004 encodability, and a
// malformed `@ZorphyIntent` that omits the required `replaySafe`.
//
// Fixtures are real Dart source resolved through `AnalysisContextCollection`,
// the same pattern `test/parser/polymorphic_ir_test.dart` uses.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Writes [sources] into a fresh temp directory, resolves [libraryName] and
/// hands its classes to [HierarchyResolver.resolveLibrary].
Future<PolymorphicIr> _resolve(
  Map<String, String> sources, {
  String libraryName = 'nodes.dart',
}) async {
  final root = Directory('test/.archetype_edge_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/$libraryName';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// A single-library fixture body: the `part` directive every fixture carries
/// plus [body].
String _fixture(String body) =>
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

$body''';

Set<ZorphyDiagnosticCode> _codes(PolymorphicIr ir) =>
    ir.diagnostics.map((d) => d.code).toSet();

void main() {
  group('archetype arity — exactly one archetype per class', () {
    test(
      'a class with no archetype is not lowered and raises nothing',
      () async {
        final ir = await _resolve({
          'nodes.dart': _fixture('''
abstract class \$Plain {
  String get id;
}
'''),
        });

        expect(ir.rootFor('Plain'), isNull);
        expect(ir.roots, isEmpty);
        expect(ir.diagnostics, isEmpty);
      },
    );

    test(
      'two archetypes: entity wins over value in either source order',
      () async {
        final entityFirst = await _resolve({
          'nodes.dart': _fixture('''
@ZorphyEntity(principalKey: #id)
@ZorphyValue()
abstract class \$Both {
  String get id;
}
'''),
        });
        final valueFirst = await _resolve({
          'nodes.dart': _fixture('''
@ZorphyValue()
@ZorphyEntity(principalKey: #id)
abstract class \$Both {
  String get id;
}
'''),
        });

        for (final ir in [entityFirst, valueFirst]) {
          final node = ir.rootFor('Both')!;
          expect(node.archetype, ArchetypeKind.entity);
          expect(node.principalKey, 'id');
          expect(ir.diagnostics, isEmpty);
        }
      },
    );

    test(
      'two archetypes: value wins over union, so isUnion stays false',
      () async {
        final ir = await _resolve({
          'nodes.dart': _fixture('''
@ZorphyUnion()
@ZorphyValue()
abstract class \$Both {
  String get kind;
}
'''),
        });

        final node = ir.rootFor('Both')!;
        expect(node.archetype, ArchetypeKind.value);
        expect(node.isUnion, isFalse);
        expect(ir.diagnostics, isEmpty);
      },
    );
  });

  group('ZORPHY_E001 — principalKey boundaries', () {
    test('a principalKey naming no field on the class is an error', () async {
      final ir = await _resolve({
        'nodes.dart': _fixture('''
@ZorphyEntity(principalKey: #missing)
abstract class \$Product {
  String get id;
}
'''),
      });

      expect(
        _codes(ir),
        contains(ZorphyDiagnosticCode.e001MissingPrincipalKey),
      );
      expect(
        ir.diagnostics
            .singleWhere(
              (d) => d.code == ZorphyDiagnosticCode.e001MissingPrincipalKey,
            )
            .message,
        contains('names no field'),
      );
    });

    test('an int principalKey is accepted', () async {
      final ir = await _resolve({
        'nodes.dart': _fixture('''
@ZorphyEntity(principalKey: #code)
abstract class \$Product {
  int get code;
}
'''),
      });

      expect(ir.rootFor('Product')!.principalKey, 'code');
      expect(ir.diagnostics, isEmpty);
    });

    test(
      'a principalKey declared only on the subtype still fails the root',
      () async {
        final ir = await _resolve({
          'nodes.dart': _fixture('''
@ZorphyEntity()
abstract class \$Product {
  String get id;
}

@ZorphyEntity(principalKey: #id)
class \$Book implements \$Product {
  String get isbn;
}
'''),
        });

        expect(
          _codes(ir),
          contains(ZorphyDiagnosticCode.e001MissingPrincipalKey),
        );
        final leaf = ir.rootFor('Product')!.allConcreteLeaves.single;
        expect(leaf.principalKey, 'id');
      },
    );
  });

  group('discriminator inheritance and collision', () {
    test('a custom discriminator key is inherited by every node', () async {
      final ir = await _resolve({
        'nodes.dart': _fixture('''
@ZorphyValue(discriminator: 'type')
abstract class \$Shape {
  String get type;
}

@ZorphyValue()
class \$Circle implements \$Shape {
  double get radius;
}
'''),
      });

      final root = ir.rootFor('Shape')!;
      expect(root.discriminatorKey, 'type');
      expect(
        root.allConcreteLeaves.map((l) => l.discriminatorKey),
        everyElement('type'),
      );
      expect(ir.diagnostics, isEmpty);
    });

    test(
      'ZORPHY_E005 fires only when a field matches the discriminator',
      () async {
        final colliding = await _resolve({
          'nodes.dart': _fixture('''
@ZorphyIntent(replaySafe: true, discriminator: 'type')
abstract class \$Command {
  String get type;
}
'''),
        });
        final clear = await _resolve({
          'nodes.dart': _fixture('''
@ZorphyIntent(replaySafe: true)
abstract class \$Command {
  String get type;
}
'''),
        });

        expect(
          _codes(colliding),
          contains(ZorphyDiagnosticCode.e005DiscriminatorCollision),
        );
        expect(clear.diagnostics, isEmpty);
      },
    );
  });

  group('ZORPHY_E004 — intent payload encodability', () {
    test('a DateTime intent field encodes as an ISO-8601 wire string', () async {
      final ir = await _resolve({
        'nodes.dart': _fixture('''
@ZorphyIntent(replaySafe: true)
abstract class \$Command {
  DateTime get at;
}
'''),
      });

      // `DateTime` is on the #600 command-payload allowlist (issue #606
      // review): it is the one temporal type the boundary codec round-trips, as
      // an ISO-8601 String (`_Shape.dateTime`, pinned by the `DateTime` row in
      // test/release/wire_capability_matrix_test.dart). `Duration`/`Uri` stay
      // fail-closed because they have no wire form.
      expect(
        _codes(ir),
        isNot(contains(ZorphyDiagnosticCode.e004FieldNotEncodable)),
      );
    });

    test('Map and List payloads stay encodable', () async {
      final ir = await _resolve({
        'nodes.dart': _fixture('''
@ZorphyIntent(replaySafe: true)
abstract class \$Command {
  Map<String, Object?> get meta;
  List<int> get tags;
}
'''),
      });

      expect(ir.diagnostics, isEmpty);
      expect(
        ir.rootFor('Command')!.fields.map((f) => f.type),
        containsAll(<String>['Map<String, Object?>', 'List<int>']),
      );
    });
  });

  group('malformed annotations never crash the resolver', () {
    test(
      'an @ZorphyIntent without the required replaySafe resolves to null',
      () async {
        final ir = await _resolve({
          'nodes.dart': _fixture('''
@ZorphyIntent()
abstract class \$Command {
  String get id;
}
'''),
        });

        final root = ir.rootFor('Command')!;
        expect(root.archetype, ArchetypeKind.intent);
        expect(root.replaySafe, isNull);
      },
    );

    test('a non-class explicitSubTypes entry is dropped, not fatal', () async {
      final ir = await _resolve({
        'nodes.dart': _fixture('''
@ZorphyValue(explicitSubTypes: [void])
abstract class \$Shape {
  String get kind;
}
'''),
      });

      expect(ir.rootFor('Shape'), isNotNull);
      expect(ir.diagnostics, isEmpty);
    });
  });
}
