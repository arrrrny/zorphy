// Paired test for lib/src/emission/polymorphic_morphing_emitter.dart: the
// `changeTo<Sibling>` / `<Source>Morphing` extensions emitted for a root with
// at least two concrete leaves. The #1447 change skips extensions whose source
// or target is declared in another library (the foreign side emits in its own
// part). Exercises the emitter through the public ArchetypeComposer facade.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/polymorphic_morphing_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _unionSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion()
abstract class $Color {
  factory $Color.red() = $ColorRed;
  factory $Color.blue() = $ColorBlue;
}

class $ColorRed implements $Color {
  const $ColorRed();
}

class $ColorBlue implements $Color {
  final int code;
  const $ColorBlue(this.code);
}
''';

Future<String> _compose(String source) async {
  final root = Directory('test/.pairing_morph_tmp').absolute;
  root.createSync(recursive: true);
  addTearDown(() => root.deleteSync(recursive: true));
  final fixture = root.createTempSync('fixture_');
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

ZorphyNodeIr _leaf(String qualifiedName, String cleanName) => ZorphyNodeIr(
  className: '\$$cleanName',
  qualifiedName: qualifiedName,
  cleanName: cleanName,
  archetype: ArchetypeKind.value,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: cleanName.toLowerCase(),
  isUnion: true,
  isSyntheticLeaf: true,
);

ZorphyNodeIr _root(List<ZorphyNodeIr> leaves) => ZorphyNodeIr(
  className: r'$Root',
  qualifiedName: r'alpha.dart#$Root',
  cleanName: 'Root',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: false,
  superTypes: const [],
  directSubTypes: leaves,
  allConcreteLeaves: leaves,
  discriminatorKey: 'kind',
  discriminatorValue: 'root',
  isUnion: true,
);

PolymorphicIr _fullIr(ZorphyNodeIr root, List<ZorphyNodeIr> leaves) =>
    PolymorphicIr(
      nodes: {
        for (final node in [root, ...leaves]) node.qualifiedName: node,
      },
      roots: [root],
      diagnostics: const [],
    );

void main() {
  test('a two-leaf root morphs both directions with changeTo', () async {
    final out = await _compose(_unionSource);
    // PolymorphicMorphingEmitter emits a `<Source>Morphing` extension per local
    // leaf and a `changeTo<Target>` method per sibling — both directions.
    expect(out, contains('Morphing'));
    expect(out, contains('changeTo'));
  });

  test('extensionName is the documented <Source>Morphing convention', () {
    expect(
      PolymorphicMorphingEmitter.extensionName(r'$ShapeCircle'),
      'ShapeCircleMorphing',
    );
  });

  test('a foreign morph target is excluded while local siblings still morph '
      '(#1447)', () {
    final a = _leaf(r'alpha.dart#$LocalA', 'LocalA');
    final b = _leaf(r'alpha.dart#$LocalB', 'LocalB');
    final foreign = _leaf(r'beta.dart#$ForeignC', 'ForeignC');
    final root = _root([a, b, foreign]);
    final classIr = _fullIr(root, [a, b, foreign]);

    final scoped = PolymorphicMorphingEmitter.withEmitter(
      ZorphyEmitter(),
      localQualNames: {
        r'alpha.dart#$Root',
        r'alpha.dart#$LocalA',
        r'alpha.dart#$LocalB',
      },
      classIr: classIr,
    );
    final out = scoped.emit(root: root, fields: const {});

    // The two local leaves morph into each other ...
    expect(out, contains('changeToLocalB'));
    expect(out, contains('changeToLocalA'));
    // ... but the foreign leaf is neither a source nor a target.
    expect(out, isNot(contains('ForeignC')));
    expect(out, isNot(contains('changeToForeignC')));
  });
}
