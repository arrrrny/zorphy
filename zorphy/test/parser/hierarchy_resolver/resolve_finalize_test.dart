// Paired test for lib/src/parser/hierarchy_resolver/resolve_finalize.dart: the
// element readers that finish a node's field metadata. `_includeInDigest`
// (zorphy#1273) defaults to true and reads
// `@ZorphyField(includeInDigest: false)` from whichever declaration carries
// the annotation, asserted through the resolver's public entry point.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.resolve_finalize_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  });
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
  group('_includeInDigest (zorphy#1273)', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$GetterDoc {
  @ZorphyField(includeInDigest: false)
  String get listed;

  @ZorphyField(includeInDigest: true)
  String get kept;

  String get plain;
}

@ZorphyValue()
final class \$SeedDoc {
  @ZorphyField(includeInDigest: false)
  final String hidden = '';

  final String plain = '';

  const \$SeedDoc({required this.plain});
}
''',
      );
    });

    test('defaults to true for an unannotated element', () {
      expect(_field(ir, r'$GetterDoc', 'plain').includeInDigest, isTrue);
    });

    test('an explicit false on the getter excludes the field', () {
      expect(_field(ir, r'$GetterDoc', 'listed').includeInDigest, isFalse);
    });

    test('an explicit true stays included', () {
      expect(_field(ir, r'$GetterDoc', 'kept').includeInDigest, isTrue);
    });

    test('reads the annotation from a real field', () {
      expect(_field(ir, r'$SeedDoc', 'hidden').includeInDigest, isFalse);
      expect(_field(ir, r'$SeedDoc', 'plain').includeInDigest, isTrue);
    });
  });
}
