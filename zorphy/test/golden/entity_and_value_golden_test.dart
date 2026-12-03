// Golden compile probes for ISSUE-003 (arrrrny/zorphy#178):
// `PolymorphicClassEmitter`.
//
// Mutation-coverage row 43 split this suite: every pure text contract moved to
// `test/runtime/polymorphic_class_emitter_test.dart` (the mutation gate runs
// only `test/runtime`, so the killing assertions must live there). What stays
// here is the `dart analyze` compile PROBE — it spawns `dart pub get` +
// `dart analyze`, which process-spawn guards bar from `test/runtime`, so it
// lives in the golden tier and is not part of the swept test command.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

/// Builds one node, wiring [children] into `directSubTypes` (and itself into
/// each child's `superTypes`/`root`) so the fixture is a real tree — the same
/// shape `HierarchyResolver` produces.
ZorphyNodeIr _node({
  required String className,
  required ArchetypeKind archetype,
  bool isSealedRoot = false,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  String? principalKey,
  String discriminatorKey = 'kind',
}) {
  final cleanName = className.replaceAll(r'$', '');
  final node = ZorphyNodeIr(
    className: className,
    cleanName: cleanName,
    archetype: archetype,
    isSealedRoot: isSealedRoot,
    isAbstractIntermediate: superTypes.isNotEmpty && children.isNotEmpty,
    isConcreteLeaf: children.isEmpty,
    superTypes: superTypes,
    directSubTypes: children,
    allConcreteLeaves: const [],
    discriminatorKey: discriminatorKey,
    discriminatorValue: cleanName,
    principalKey: principalKey,
    replaySafe: null,
    isSyntheticLeaf: false,
  );
  return node;
}

PolymorphicField _field(String name, String type, {bool nullable = false}) =>
    PolymorphicField(name: name, type: type, isNullable: nullable);

/// Writes [emitted] into a throwaway package that depends on the real
/// `zorphy_annotation`, then runs `dart analyze` on it.
///
/// A `contains(...)` assertion cannot prove the output BUILDS — the emitter's
/// real defects (an undefined `_sentinel`, a one-argument `Object.hash`) were
/// all invisible to text checks. This is the probe that catches them.
({int exitCode, String output}) _analyzeEmitted(String emitted) {
  final annotationRoot = Directory.current.parent.uri
      .resolve('zorphy_annotation/')
      .toFilePath();
  final probeParent = Directory('test/.golden_compile_$pid')
    ..createSync(recursive: true);
  final probe = probeParent.createTempSync('issue_178_');
  addTearDown(() => probe.deleteSync(recursive: true));

  File('${probe.path}/pubspec.yaml').writeAsStringSync(
    'name: golden_probe\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: $annotationRoot\n',
  );
  Directory('${probe.path}/lib').createSync();
  File('${probe.path}/lib/emitted.dart').writeAsStringSync(
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n"
    '$emitted',
  );

  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: probe.path);
  if (pubGet.exitCode != 0) {
    return (
      exitCode: pubGet.exitCode,
      output: 'dart pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}',
    );
  }

  final analyze = Process.runSync('dart', [
    'analyze',
    '--no-fatal-warnings',
    'lib/emitted.dart',
  ], workingDirectory: probe.path);
  return (
    exitCode: analyze.exitCode,
    output: '${analyze.stdout}\n${analyze.stderr}',
  );
}

void main() {
  group('emitted source compiles', () {
    test('the emitted hierarchy is valid Dart against zorphy_annotation', () {
      // A text assertion cannot prove the output BUILDS — this check did not
      // exist at first, and the source it now guards had 17 analyzer issues
      // that every `contains(...)` in the runtime suite happily passed.
      // `_analyzeEmitted` writes the library into a throwaway package that
      // depends on the real `zorphy_annotation`, then analyzes it.
      final leaf = _node(
        className: r'$OrderNotification',
        archetype: ArchetypeKind.entity,
        principalKey: 'id',
      );
      final root = _node(
        className: r'$Notification',
        archetype: ArchetypeKind.entity,
        isSealedRoot: true,
        principalKey: 'id',
        children: [leaf],
      );

      final emitted = const PolymorphicClassEmitter().emit(
        root: root,
        fields: {
          r'$Notification': [
            _field('id', 'String'),
            _field('createdAt', 'DateTime'),
          ],
          r'$OrderNotification': [
            _field('id', 'String'),
            _field('createdAt', 'DateTime'),
            _field('orderId', 'String'),
            _field('note', 'String', nullable: true),
          ],
        },
      );

      final result = _analyzeEmitted(emitted);
      expect(
        result.exitCode,
        0,
        reason: 'emitted source does not analyze:\n${result.output}',
      );
    });
  });

  group('emitNode output compiles', () {
    test('a standalone fragment analyzes on its own', () {
      // Companion to the runtime text pin: `emitNode` advertises itself for a
      // caller that owns the traversal, so its output must compile in
      // isolation — a nullable field references `_sentinel`, which the
      // fragment declares alongside its private type.
      final node = _node(
        className: r'$Profile',
        archetype: ArchetypeKind.value,
      );
      final source = const PolymorphicClassEmitter().emitNode(
        node: node,
        fields: [_field('nickname', 'String', nullable: true)],
      );

      final result = _analyzeEmitted(source);
      expect(
        result.exitCode,
        0,
        reason: 'emitNode output does not analyze:\n${result.output}',
      );
    });
  });
}
