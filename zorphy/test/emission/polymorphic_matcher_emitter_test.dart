// Paired test for lib/src/emission/polymorphic_matcher_emitter.dart: the
// `when` / `maybeWhen` matcher emitted for a union root. The #1447 change
// withholds the exhaustive matcher when a variant is declared in another
// library (not in the local qualified names) — the emitter must return an
// empty fragment then, and a fully-local union must still emit its matcher.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/polymorphic_matcher_emitter.dart';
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
  final root = Directory('test/.pairing_matcher_tmp').absolute;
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
  test('a fully-local union emits its when matcher', () async {
    final out = await _compose(_unionSource);
    // PolymorphicMatcherEmitter.extensionName: '<Root>WhenE'; the `when`
    // method arms every concrete variant.
    expect(out, contains('ColorWhenE'));
    expect(out, contains('when<'));
  });

  test('extensionName is the documented <Root>WhenE convention', () {
    expect(PolymorphicMatcherEmitter.extensionName(r'$Color'), 'ColorWhenE');
  });

  test(
    'withholds the exhaustive matcher when a variant is foreign (#1447)',
    () {
      final local = _leaf(r'alpha.dart#$Local', 'Local');
      final foreign = _leaf(r'beta.dart#$Foreign', 'Foreign');
      final root = _root([local, foreign]);
      final classIr = _fullIr(root, [local, foreign]);

      final scoped = PolymorphicMatcherEmitter.withEmitter(
        ZorphyEmitter(),
        localQualNames: {r'alpha.dart#$Root', r'alpha.dart#$Local'},
        classIr: classIr,
      );
      expect(scoped.emit(root: root, fields: const {}), isEmpty);

      // Every variant in scope still yields the exhaustive matcher.
      final allLocal = PolymorphicMatcherEmitter.withEmitter(
        ZorphyEmitter(),
        localQualNames: {
          r'alpha.dart#$Root',
          r'alpha.dart#$Local',
          r'beta.dart#$Foreign',
        },
        classIr: classIr,
      );
      expect(
        allLocal.emit(root: root, fields: const {}),
        contains('RootWhenE'),
      );
    },
  );

  test('the when/maybeWith callbacks are lowerFirst\'d and maybeWith is emitted', () async {
    final out = await _compose(_unionSource);
    expect(out, contains('maybeWhen<'), reason: 'maybeWith method emitted');
    // the switch callbacks use the lowerFirst'd clean names, not the raw $ColorX
    expect(out, contains('colorRed(value)'), reason: '_lowerFirst applied to ColorRed');
    expect(out, contains('colorBlue(value)'), reason: '_lowerFirst applied to ColorBlue');
  });

  test('a leaf whose lowerFirst collides with a reserved name is uniquified', () {
    // 'callback' lowerFirsts to the reserved name 'callback', so the arm
    // parameter must be uniquified to 'callback2' (polymorphic_matcher_emitter.dart:246-254).
    final leaf = _leaf(r'alpha.dart#$Callback', 'callback');
    final root = _root([leaf]);
    final classIr = _fullIr(root, [leaf]);
    final out = PolymorphicMatcherEmitter.withEmitter(
      ZorphyEmitter(),
      localQualNames: {r'alpha.dart#$Root', r'alpha.dart#$Callback'},
      classIr: classIr,
    ).emit(root: root, fields: const {});
    expect(out, contains('callback2'), reason: 'reserved-name collision uniquified to callback2');
  });
}
