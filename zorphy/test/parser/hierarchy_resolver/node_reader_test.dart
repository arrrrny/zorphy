// Paired test for lib/src/parser/hierarchy_resolver/node_reader.dart: a
// declaration's members are read once, here, into the IR every emitter
// consumes. The field metadata this file reads (wire name, redaction, the
// `@ZorphyMock` hint on either declaration form, a computed getter's
// exclusion) is asserted through the resolver's public entry point.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.node_reader_1076_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() => fixture.deleteSync(recursive: true));
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

ZorphyFieldIr _field(PolymorphicIr ir, String node, String name) =>
    ir.nodeFor(node)!.fields.singleWhere((field) => field.name == name);

void main() {
  group('field metadata', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

enum Status { idle, busy }

@ZorphyEntity(principalKey: #id)
abstract class \$Probe {
  String get id;

  @ZorphyField(wireName: 'identifier')
  String get key;

  @ZorphyRedacted()
  String get secret;

  @ZorphyMock(preset: 'email')
  String get email;

  @ZorphyMock(example: [7, 8])
  List<int> get numbers;

  List<Status> get statuses;
}
''',
      );
    });

    test('wire metadata is read from the getter', () {
      expect(_field(ir, r'$Probe', 'key').wireName, 'identifier');
    });

    test('redaction is read from the getter', () {
      expect(_field(ir, r'$Probe', 'secret').isRedacted, isTrue);
    });

    test('a @ZorphyMock preset is read from the getter', () {
      expect(_field(ir, r'$Probe', 'email').mockHint?.preset, 'email');
    });

    test('a @ZorphyMock example is lowered onto the field', () {
      expect(_field(ir, r'$Probe', 'numbers').mockHint?.example, [7, 8]);
    });

    test('the enum element type is recorded for a collection of enums', () {
      expect(_field(ir, r'$Probe', 'statuses').enumElementTypes, {'Status'});
    });

    test('an unannotated field carries no mock hint', () {
      expect(_field(ir, r'$Probe', 'id').mockHint, isNull);
    });
  });

  test(
    'a @ZorphyMock on the field behind a field-formal parameter is read',
    () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$Seeded {
  @ZorphyMock(example: 3)
  final int count;

  const \$Seeded({required this.count});
}
''',
      );
      expect(_field(ir, r'$Seeded', 'count').mockHint?.example, 3);
    },
  );

  test(
    'a computed getter overriding an inherited one is not a payload field',
    () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Base {
  String get id;

  String? get documentId;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Probe implements \$Base {
  @override
  String? get documentId => null;
}
''',
      );
      final probe = ir.nodeFor(r'$Probe')!;
      expect(
        probe.fields.map((field) => field.name),
        isNot(contains('documentId')),
      );
      expect(probe.isComputedMember('documentId'), isTrue);
    },
  );

  test('a non-archetype interface is kept as written', () async {
    final ir = await _resolve(
      '$_annotationImport'
      '''
part 'nodes.zorphy.dart';

abstract interface class Marker {}

@ZorphyValue()
abstract class \$Tagged implements Marker {
  String get tag;
}
''',
    );
    expect(ir.nodeFor(r'$Tagged')!.declaredInterfaces, ['Marker']);
  });
}
