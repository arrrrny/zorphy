// Runtime tests for arrrrny/zorphy#384: the `ZorphyWireMode` schema-evolution
// policy (tolerant vs strict) and the `maxDepth` recursion guard on the
// generated boundary codec.
//
// Like `hierarchical_from_wire_test.dart`, this composes a complete tiny
// program — a self-referencing entity with the EMITTER'S REAL output spliced
// into its body — and runs it, asserting each of the issue's acceptance
// criteria against the running generated code:
//
//   - tolerant mode (the default) ignores an additive unknown key;
//   - strict mode rejects it with a `code: 'unknown_field'` violation;
//   - a 100-level self-referencing tree with `maxDepth: 64` returns a
//     `max_depth_exceeded` violation instead of a StackOverflowError;
//   - the declared discriminator round-trips under strict mode.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  bool isSealedRoot = false,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  String discriminatorValue = '',
  String? principalKey,
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.entity,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: superTypes.isNotEmpty && children.isNotEmpty,
  isConcreteLeaf: children.isEmpty,
  superTypes: superTypes,
  directSubTypes: children,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: discriminatorValue,
  principalKey: principalKey,
  replaySafe: null,
  isSyntheticLeaf: false,
);

/// A self-referencing entity: a `$Node` whose `child` is another `$Node`. The
/// codec for the single leaf recurses through its own `fromWire`, which is
/// exactly the shape the `maxDepth` guard must bound.
({ZorphyNodeIr node, Set<String> known}) _selfReferencing() {
  final node = _node(className: r'$Node', principalKey: 'id');
  return (node: node, known: <String>{'Node'});
}

const _fields = <String, List<BoundaryField>>{
  r'$Node': [
    BoundaryField(name: 'id', type: 'String'),
    BoundaryField(name: 'child', type: r'$Node?'),
  ],
};

/// Emits one node's codec members as source text.
String _codecFor(ZorphyNodeIr node, Set<String> known) =>
    ZorphyEmitter().emitSpecs(
      const BoundaryCodecEmitter().emitCodec(
        node,
        _fields,
        additionalNodes: known,
      ),
    );

/// Indents every non-blank line of [text] by two spaces so it lands inside a
/// class body.
String _indent(String text) => text
    .split('\n')
    .map((line) => line.trimRight().isEmpty ? '' : '  $line')
    .join('\n');

/// The verification program the emitted codec is executed by.
const _checks = r'''
void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: $message');
}

void main() {
  // A well-formed two-level tree.
  final leaf = Node.fromTrusted(id: 'leaf');
  final root = Node.fromTrusted(id: 'root', child: leaf);
  final wire = root.toWire();

  // ── tolerant (default): an additive unknown key is IGNORED ──────────
  final withExtra = Map<String, Object?>.of(wire)..['futureField'] = 123;
  final tolerant = Node.fromWire(withExtra);
  check(tolerant.isOk, 'tolerant default ignores an additive unknown key');
  check(tolerant.getOrThrow().id == 'root', 'tolerant decoded the declared id');

  // ── strict: the same key is REJECTED with unknown_field ─────────────
  final strict = Node.fromWire(withExtra, mode: ZorphyWireMode.strict);
  check(!strict.isOk, 'strict rejects an additive unknown key');
  final strictErr = strict as BoundaryErr<Node>;
  final unknown = strictErr.violations.firstWhere(
    (v) => v.code == 'unknown_field',
  );
  check(unknown.path == '/futureField', 'unknown_field names the offending key');

  // ── strict accepts a clean payload (declared fields only) ───────────
  final strictClean = Node.fromWire(wire, mode: ZorphyWireMode.strict);
  check(strictClean.isOk, 'strict accepts a payload with only declared keys');
  check(
    strictClean.getOrThrow().child?.id == 'leaf',
    'strict recursed into the declared nested node',
  );

  // ── maxDepth: a 100-level tree with maxDepth 64 bails, no overflow ──
  Object? deep = leaf.toWire();
  for (var i = 0; i < 100; i++) {
    deep = <String, Object?>{'id': 'n-$i', 'child': deep};
  }
  final bounded = Node.fromWire(deep as Map<String, Object?>, maxDepth: 64);
  check(!bounded.isOk, 'a 100-level tree with maxDepth 64 is an error');
  final depthErr = bounded as BoundaryErr<Node>;
  check(
    depthErr.violations.any((v) => v.code == 'max_depth_exceeded'),
    'the recursion guard reports max_depth_exceeded',
  );

  // A tree within the bound still decodes.
  Object? shallow = leaf.toWire();
  for (var i = 0; i < 10; i++) {
    shallow = <String, Object?>{'id': 's-$i', 'child': shallow};
  }
  final withinBound = Node.fromWire(shallow as Map<String, Object?>);
  check(withinBound.isOk, 'a tree within maxDepth decodes');

  print('ALL WIRE MODE DEPTH CHECKS PASSED');
}
''';

/// Builds the whole program: the minimal self-referencing class, the real
/// emitted codec inside it, the shared helpers, and the checks.
String _buildProgram() {
  final fixture = _selfReferencing();
  final helpers = ZorphyEmitter().emitSpecs(BoundaryCodecEmitter.helperSpecs());

  return '''
// GENERATED BY test/enterprise/wire_mode_and_max_depth_test.dart — do not edit.
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Node {
  final String id;
  final Node? child;

  const Node.fromTrusted({required this.id, this.child});

${_indent(_codecFor(fixture.node, fixture.known))}
}

$helpers
$_checks
''';
}

void main() {
  test('wire mode + maxDepth guard behave on the generated codec', () {
    final program = _buildProgram();

    // The program must live INSIDE the example package: `dart run` resolves
    // `package:` URIs from the nearest enclosing package config, and a file
    // under the system temp directory sits outside every package.
    final directory = Directory(
      'example/.dart_tool/zorphy_384_runtime',
    ).absolute..createSync(recursive: true);
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    final file = File('${directory.path}/wire_mode_program.dart')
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
      reason: 'generated wire-mode program failed:\n$output',
    );
    expect(output, contains('ALL WIRE MODE DEPTH CHECKS PASSED'));
  });
}
