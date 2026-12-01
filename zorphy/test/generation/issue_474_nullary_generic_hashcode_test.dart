// Reproduction for #474: a nullary generic union leaf (`AsyncSliceIdle<T>`,
// `AsyncSliceLoading<T>`) emits `==` as `other is AsyncSliceIdle` (ignoring T)
// but `hashCode` as `runtimeType.hashCode` (including T). The two therefore
// disagree across element types, breaking the `a == b => a.hashCode ==
// b.hashCode` contract and letting a Set hold both an `AsyncSlice<int>.idle()`
// and an `AsyncSlice<String>.idle()` even though they are `==`.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  required bool isSealedRoot,
  required bool isConcreteLeaf,
  List<ZorphyNodeIr> children = const [],
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.value,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: false,
  isConcreteLeaf: isConcreteLeaf,
  superTypes: const [],
  directSubTypes: children,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: className.replaceAll(r'$', ''),
  principalKey: null,
  typeParameters: typeParameters,
  fields: const [],
);

void main() {
  test('a nullary generic union leaf hashes consistently with ==', () {
    final idle = _node(
      className: r'$AsyncSliceIdle',
      isSealedRoot: false,
      isConcreteLeaf: true,
      typeParameters: const ['T'],
    );
    final loading = _node(
      className: r'$AsyncSliceLoading',
      isSealedRoot: false,
      isConcreteLeaf: true,
      typeParameters: const ['T'],
    );
    final root = _node(
      className: r'$AsyncSlice',
      isSealedRoot: true,
      isConcreteLeaf: false,
      typeParameters: const ['T'],
      children: [idle, loading],
    );

    final emitted = const PolymorphicClassEmitter().emit(
      root: root,
      fields: {},
    );

    final program =
        '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

$emitted

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  // The `==`/`hashCode` under test live on the LEAF, so construct the leaves
  // directly (the root's `idle()` redirects to `const AsyncSliceIdle<T>()`).
  final a = const AsyncSliceIdle<int>();
  final b = const AsyncSliceIdle<String>();
  check(a == b, 'nullary leaves of the same class must be == across T');
  check(a.hashCode == b.hashCode,
      'equal nullary leaves must hash equal across T (a == b => hash equal)');

  final both = <Object>{a, b};
  check(both.length == 1,
      'a Set must collapse equal nullary leaves to one element, got \${both.length}');

  print('NULLARY GENERIC HASHCODE CHECKS PASSED');
}
''';

    final directory = Directory(
      'example/.dart_tool/zorphy_474_runtime',
    ).absolute..createSync(recursive: true);
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    final file = File('${directory.path}/nullary_generic_hashcode_program.dart')
      ..writeAsStringSync(program);

    final result = Process.runSync(
      Platform.resolvedExecutable,
      ['run', file.path],
      workingDirectory: 'example',
      stdoutEncoding: const SystemEncoding(),
      stderrEncoding: const SystemEncoding(),
    );
    final output = '${result.stdout}\n${result.stderr}';
    expect(
      result.exitCode,
      0,
      reason:
          'generated nullary-generic-hashcode program failed:\n$output\n'
          '---program---\n$program',
    );
    expect(output, contains('NULLARY GENERIC HASHCODE CHECKS PASSED'));
  });
}
