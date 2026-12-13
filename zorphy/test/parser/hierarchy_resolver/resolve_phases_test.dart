// Paired test for lib/src/parser/hierarchy_resolver/resolve_phases.dart:
// `@ZorphyMock` lowering is the phase that turns a source annotation constant
// into the IR hint the mock emitter consumes.
//
// Two defects are pinned here (zorphy#1076):
//
//   * an example that is not a Dart literal (`Tier.free`) made
//     `ConstantReader.literalValue` throw `FormatException`, aborting library
//     resolution. It must lower to "no example" instead, keeping a usable
//     preset;
//   * `literalValue` converts only the outermost constant, so a `[7, 8]`
//     example arrived as `[DartObject, DartObject]` and the emitter's kind
//     check silently rejected it. Collection elements, keys and values must be
//     lowered recursively.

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
  final root = Directory('test/.resolve_phases_tmp').absolute.path;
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
  group('@ZorphyMock lowering (zorphy#1076)', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

enum Tier { free, paid }

@ZorphyValue()
abstract class \$Doc {
  @ZorphyMock(example: Tier.free)
  Tier get tier;

  @ZorphyMock(preset: 'email', example: Tier.free)
  String get email;

  @ZorphyMock(example: [7, 8])
  List<int> get numbers;

  @ZorphyMock(example: {7, 8})
  Set<int> get tags;

  @ZorphyMock(example: {1: 10})
  Map<int, int> get prices;

  @ZorphyMock(example: 'plain')
  String get label;
}
''',
      );
    });

    test('a non-literal example is dropped instead of aborting resolution', () {
      expect(_field(ir, r'$Doc', 'tier').mockHint, isNull);
    });

    test('a usable preset survives a non-literal example', () {
      final hint = _field(ir, r'$Doc', 'email').mockHint!;
      expect(hint.preset, 'email');
      expect(hint.example, isNull);
    });

    test('list elements are lowered to Dart literals', () {
      expect(_field(ir, r'$Doc', 'numbers').mockHint!.example, [7, 8]);
    });

    test('set elements are lowered to Dart literals', () {
      expect(_field(ir, r'$Doc', 'tags').mockHint!.example, {7, 8});
    });

    test('map keys and values are lowered to Dart literals', () {
      expect(_field(ir, r'$Doc', 'prices').mockHint!.example, {1: 10});
    });

    test('a scalar example is unchanged', () {
      expect(_field(ir, r'$Doc', 'label').mockHint!.example, 'plain');
    });
  });
}
