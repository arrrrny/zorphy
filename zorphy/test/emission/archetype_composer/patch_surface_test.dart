// Paired test for lib/src/emission/archetype_composer/patch_surface.dart: the
// patch surface emitted for an entity hierarchy — the sealed root patch, one
// patch per concrete leaf, and the patchable fields. Exercises the private
// part through the public ArchetypeComposer facade.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

const _hierarchySource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity()
abstract class $Shape {
  factory $Shape.circle() = $ShapeCircle;
  factory $Shape.square() = $ShapeSquare;
  String get name;
}

class $ShapeCircle implements $Shape {
  @override
  final String name;
  const $ShapeCircle(this.name);
}

class $ShapeSquare implements $Shape {
  @override
  final String name;
  final int sides;
  const $ShapeSquare(this.name, this.sides);
}
''';

Future<String> _compose(String source) async {
  final root = Directory('test/.pairing_patch_tmp').absolute;
  root.createSync(recursive: true);
  addTearDown(() => root.deleteSync(recursive: true));
  final fixture = root.createTempSync('fixture_');
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved = await collection
      .contextFor(path)
      .currentSession
      .getResolvedLibrary(path) as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

void main() {
  test('an entity hierarchy emits its root patch', () async {
    final out = await _compose(_hierarchySource);
    // _emitEntityPatches (patch_surface.dart) emits the sealed `<Root>Patch`
    // for the hierarchy, carrying the patchable fields/lenses.
    expect(out, contains('ShapePatch'));
  });
}