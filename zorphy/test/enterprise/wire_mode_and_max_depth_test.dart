// Runtime tests for arrrrny/zorphy#384: the `ZorphyWireMode` schema-evolution
// policy (tolerant vs strict) and the `maxDepth` recursion guard on the
// generated boundary codec — in BOTH directions.
//
// Like `hierarchical_from_wire_test.dart`, this composes a complete tiny
// program — the EMITTER'S REAL output spliced into real classes — and runs it,
// asserting each of the issue's acceptance criteria against the running
// generated code:
//
//   - tolerant mode (the default) ignores an additive unknown key;
//   - strict mode rejects it with a `code: 'unknown_field'` violation, at an
//     RFC 6901-escaped pointer;
//   - a 100-level self-referencing tree with `maxDepth: 64` returns a
//     `max_depth_exceeded` violation instead of a StackOverflowError;
//   - the declared discriminator round-trips under strict mode through a REAL
//     sealed root (dispatch), and a flat polymorphic payload decodes at
//     `maxDepth: 0` because dispatch consumes no structural depth;
//   - a recursive GENERIC codec cannot reset the guard: the decoder receives
//     `mode`/`depth`/`maxDepth` and a 20 000-level `Box` still bails;
//   - the encode side is bounded by the same number (`toWire` throws a
//     structured `max_depth_exceeded` StateError instead of overflowing).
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
  List<String> typeParameters = const [],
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
  principalKeyFields: principalKey == null
      ? const []
      : List<String>.unmodifiable([principalKey]),
  replaySafe: null,
  isSyntheticLeaf: false,
  typeParameters: typeParameters,
);

/// A self-referencing entity: a `$Node` whose `child` is another `$Node`. The
/// codec for the single leaf recurses through its own `fromWire`, which is
/// exactly the shape the `maxDepth` guard must bound.
({ZorphyNodeIr node, Set<String> known}) _selfReferencing() {
  final node = _node(className: r'$Node', principalKey: 'id');
  return (node: node, known: <String>{'Node'});
}

/// A REAL sealed hierarchy: a root with one concrete leaf, so the emitted
/// dispatch and the leaf's own discriminator stamp are both exercised. The
/// earlier fixture was a standalone node with no `superTypes`, which is why the
/// claimed discriminator coverage proved nothing.
({ZorphyNodeIr root, ZorphyNodeIr leaf, Set<String> known}) _sealed() {
  final root = _node(
    className: r'$Notification',
    isSealedRoot: true,
    discriminatorValue: '',
  );
  final leaf = _node(
    className: r'$OrderNotification',
    superTypes: [root],
    discriminatorValue: 'order',
  );
  return (
    root: _node(
      className: r'$Notification',
      isSealedRoot: true,
      children: [leaf],
      discriminatorValue: '',
    ),
    leaf: leaf,
    known: <String>{'Notification', 'OrderNotification'},
  );
}

/// A generic concrete leaf whose `item` field is the type parameter — the
/// ZRP-009 shape a recursive generic codec is built from.
({ZorphyNodeIr node, Set<String> known}) _genericBox() {
  final node = _node(className: r'$Box', typeParameters: ['T']);
  return (node: node, known: const <String>{});
}

const _fields = <String, List<BoundaryField>>{
  r'$Node': [
    BoundaryField(name: 'id', type: 'String'),
    BoundaryField(name: 'child', type: r'$Node?'),
  ],
  r'$Notification': [],
  r'$OrderNotification': [BoundaryField(name: 'id', type: 'String')],
  r'$Box': [BoundaryField(name: 'item', type: 'T')],
};

/// Emits one node's codec members as source text.
String _codecFor(ZorphyNodeIr node, Set<String> known, {int? maxDepth}) =>
    ZorphyEmitter().emitSpecs(
      BoundaryCodecEmitter(maxDepth: maxDepth)
          .emitCodec(node, _fields, additionalNodes: known),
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

  // ── strict: the pointer is RFC 6901 escaped, never ambiguous ────────
  final slashed = Map<String, Object?>.of(wire)..['a/b'] = 1;
  final tilde = Map<String, Object?>.of(wire)..['~1'] = 1;
  final escaped = Node.fromWire(slashed, mode: ZorphyWireMode.strict)
      as BoundaryErr<Node>;
  check(
    escaped.violations.any((v) => v.path == '/a~1b'),
    'a key holding / is escaped in the pointer',
  );
  final tildeErr = Node.fromWire(tilde, mode: ZorphyWireMode.strict)
      as BoundaryErr<Node>;
  check(
    tildeErr.violations.any((v) => v.path == '/~01'),
    'a key holding ~ is escaped in the pointer',
  );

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

  // ── the declared discriminator round-trips under STRICT mode ────────
  // This is the case the old standalone fixture could not exercise: dispatch
  // through the sealed root, then the leaf's own tag accepted back.
  final order = const OrderNotification.fromTrusted(id: 'o-1');
  final orderWire = order.toWire();
  check(orderWire['kind'] == 'order', 'toWire stamps the declared tag');
  final dispatched = Notification.fromWire(
    orderWire,
    mode: ZorphyWireMode.strict,
  );
  check(dispatched.isOk, 'strict dispatch accepts the declared discriminator');
  check(
    dispatched.getOrThrow().id == 'o-1',
    'dispatch re-typed the leaf onto the root contract',
  );
  final unknownTag = Notification.fromWire(
    <String, Object?>{'kind': 'nope', 'id': 'x'},
    mode: ZorphyWireMode.strict,
  );
  check(!unknownTag.isOk, 'an unknown tag is a structured error');

  // ── dispatch consumes NO structural depth ───────────────────────────
  // A flat polymorphic payload is one leaf, no field traversal: `maxDepth: 0`
  // must still accept it. Charging dispatch a level (the pre-fix behaviour)
  // rejected it outright.
  final flat = Notification.fromWire(orderWire, maxDepth: 0);
  check(flat.isOk, 'a flat polymorphic payload decodes at maxDepth 0');

  // ── the encode side is bounded by the same number ───────────────────
  // A 20 000-node chain would overflow an unguarded `toWire`; the guard must
  // throw a STRUCTURED StateError naming max_depth_exceeded instead.
  Node chain = leaf;
  for (var i = 0; i < 20000; i++) {
    chain = Node.fromTrusted(id: 'c-$i', child: chain);
  }
  Object? encodeFailure;
  try {
    chain.toWire(maxDepth: 64);
  } on StateError catch (error) {
    encodeFailure = error;
  }
  check(encodeFailure != null, 'a 20 000-node chain does not overflow toWire');
  check(
    encodeFailure.toString().contains('max_depth_exceeded'),
    'the encode guard names max_depth_exceeded',
  );
  // Within the bound the same call succeeds.
  check(
    Node.fromTrusted(id: 'ok', child: leaf).toWire(maxDepth: 64)['id'] == 'ok',
    'an encode within maxDepth succeeds',
  );

  // ── a recursive GENERIC codec cannot reset the guard ────────────────
  // `Box<T>`'s decoder is the caller's function; it receives the policy and
  // forwards it, so the recursion is bounded exactly like a static one. The
  // pre-fix decoder type carried `raw` only, so every level re-entered at
  // depth 0 in tolerant mode and 20 000 levels overflowed with maxDepth: 2.
  Object? boxDeep = <String, Object?>{'item': <String, Object?>{'n': 0}};
  for (var i = 0; i < 20000; i++) {
    boxDeep = <String, Object?>{'item': boxDeep};
  }
  final boxBounded = Box.fromWire<int>(
    boxDeep as Map<String, Object?>,
    (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) =>
        decodeBox(raw, mode: mode, depth: depth, maxDepth: maxDepth),
    maxDepth: 2,
  );
  check(!boxBounded.isOk, 'a recursive generic decode is bounded too');
  check(
    (boxBounded as BoundaryErr<Box<int>>).violations.any(
      (v) => v.code == 'max_depth_exceeded',
    ),
    'the generic recursion reports max_depth_exceeded',
  );
  // …and the policy is FORWARDED, not reset: a strict decode of an additive
  // key at the inner level still rejects it.
  final boxStrict = Box.fromWire<int>(
    <String, Object?>{'item': <String, Object?>{'n': 1, 'extra': true}},
    (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) =>
        decodeBox(raw, mode: mode, depth: depth, maxDepth: maxDepth),
    mode: ZorphyWireMode.strict,
  );
  check(!boxStrict.isOk, 'strict mode reaches the generic inner decode');

  // ── the encode guard message reports the RUNTIME maxDepth ───────────
  // The generated `toWire` is built with the emitter's default `maxDepth: 64`,
  // but the guard must name the value the CALLER passed, not the generation-time
  // default baked into the source (arrrrny/zorphy#802). A `maxDepth: 2` call
  // that trips at depth 3 must say `maxDepth 2`, matching the decode side's
  // truthful `depth <= $maxDepth`.
  Node deepChain = leaf;
  for (var i = 0; i < 5; i++) {
    deepChain = Node.fromTrusted(id: 'd-$i', child: deepChain);
  }
  Object? runtimeGuard;
  try {
    deepChain.toWire(maxDepth: 2);
  } on StateError catch (error) {
    runtimeGuard = error;
  }
  check(runtimeGuard != null, 'a maxDepth:2 encode trips the guard');
  check(
    runtimeGuard.toString().contains('maxDepth 2'),
    'the encode guard message names the RUNTIME maxDepth (2), not 64',
  );

  // ── a GENERIC HOP cannot reset the depth count ─────────────────────
  // `GMBox<T>` encodes its `T item` through the runtime archetype guard. If
  // that hop called `item.toWire()` bare, every nested box would restart at
  // depth 0 and a cyclic chain would recurse without a bound. It forwards
  // `depth + 1` (and the bound), so the count is cumulative.
  GMBox<Object> nested(int levels) {
    GMBox<Object> box = const GMBox<Object>.fromTrusted(item: 1);
    for (var i = 0; i < levels; i++) {
      box = GMBox<Object>.fromTrusted(item: box);
    }
    return box;
  }

  Object? hopFailure;
  try {
    nested(3).toWire(maxDepth: 2);
  } on StateError catch (error) {
    hopFailure = error;
  }
  check(hopFailure != null, 'a three-hop generic chain trips maxDepth 2');
  check(
    hopFailure.toString().contains('max_depth_exceeded'),
    'the generic hop names max_depth_exceeded',
  );
  check(
    nested(2).toWire(maxDepth: 2)['item'] != null,
    'a generic chain within maxDepth still encodes',
  );

  // Control: the explicit encoder path already forwarded the policy.
  Object? encoderFailure;
  try {
    nested(3).toWire(encodeT: encodeForward, maxDepth: 2);
  } on StateError catch (error) {
    encoderFailure = error;
  }
  check(
    encoderFailure != null,
    'the explicit encoder path is bounded the same way',
  );

  // ── a SELF-REFERENCING collection under an unencoded T is bounded ──
  // The runtime fallback recurses element-wise through List/Map. Without a
  // depth count carried through those branches the guard at the entry of
  // `toWire` never sees the nesting and the stack dies; with it, the same
  // structured StateError the archetype path throws comes out.
  final cyclic = <Object?>[];
  cyclic.add(cyclic);
  Object? cycleFailure;
  try {
    GMBox<Object>.fromTrusted(item: cyclic).toWire(maxDepth: 2);
  } on StateError catch (error) {
    cycleFailure = error;
  }
  check(
    cycleFailure != null,
    'a self-referencing generic collection does not overflow the stack',
  );
  check(
    cycleFailure.toString().contains('max_depth_exceeded'),
    'the self-referencing generic collection names max_depth_exceeded',
  );
  check(
    GMBox<Object>.fromTrusted(
          item: <Object?>[1, 2],
        ).toWire(maxDepth: 64)['item'] !=
        null,
    'a finite generic collection still encodes',
  );

  print('ALL WIRE MODE DEPTH CHECKS PASSED');
}

/// Forwards the recursion policy it is handed, like a real type argument's
/// encoder.
Map<String, Object?> encodeForward(
  Object value, {
  int depth = 0,
  int maxDepth = 64,
}) => (value as ZorphyPolymorphicBase).toWire(depth: depth, maxDepth: maxDepth);

/// The type argument's own codec: a recursive `Box<int>` decode that forwards
/// the policy it was handed instead of restarting at depth 0.
ZorphyBoundaryResult<int> decodeBox(
  Map<String, Object?> raw, {
  ZorphyWireMode mode = ZorphyWireMode.tolerant,
  int depth = 0,
  int maxDepth = 64,
}) {
  if (depth > maxDepth) {
    return const BoundaryErr<int>(
      targetType: 'int',
      violations: <FieldViolation>[
        FieldViolation(
          path: '',
          expected: 'depth <= maxDepth',
          actual: 'too deep',
          code: 'max_depth_exceeded',
        ),
      ],
    );
  }
  final inner = raw['item'];
  if (inner is Map<String, Object?>) {
    return decodeBox(inner, mode: mode, depth: depth + 1, maxDepth: maxDepth);
  }
  final n = inner is int ? inner : null;
  return n == null
      ? const BoundaryErr<int>(
          targetType: 'int',
          violations: <FieldViolation>[
            FieldViolation(
              path: '/item',
              expected: 'int',
              actual: 'not an int',
            ),
          ],
        )
      : BoundaryOk<int>(n);
}
''';

/// Builds the whole program: the minimal self-referencing class, the real
/// sealed root/leaf pair, the generic box, the real emitted codecs inside
/// them, the shared helpers, and the checks.
String _buildProgram() {
  final fixture = _selfReferencing();
  final sealed = _sealed();
  final box = _genericBox();
  final nodes = [fixture.node, sealed.root, sealed.leaf, box.node];
  final helpers = ZorphyEmitter().emitSpecs(
    BoundaryCodecEmitter.usedHelperSpecs(
      nodes,
      _fields,
      additionalNodes: <String>{
        ...fixture.known,
        ...sealed.known,
        ...box.known,
      },
    ),
  );

  return '''
// GENERATED BY test/enterprise/wire_mode_and_max_depth_test.dart — do not edit.
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Node {
  final String id;
  final Node? child;

  const Node.fromTrusted({required this.id, this.child});

${_indent(_codecFor(fixture.node, fixture.known, maxDepth: 64))}
}

final class Notification {
  final String id;

  const Notification({required this.id});

  const Notification.fromTrusted({required String id}) : this(id: id);

${_indent(_codecFor(sealed.root, sealed.known, maxDepth: 64))}
}

final class OrderNotification extends Notification {
  const OrderNotification({required String id}) : super(id: id);

  const OrderNotification.fromTrusted({required String id}) : this(id: id);

${_indent(_codecFor(sealed.leaf, sealed.known, maxDepth: 64))}
}

final class Box<T> {
  final T item;

  const Box.fromTrusted({required this.item});

${_indent(_codecFor(box.node, box.known, maxDepth: 64))}
}

final class GMBox<T>
    implements ZorphyPolymorphicBase, ZorphyBoundedWireEncodable {
  final T item;

  const GMBox.fromTrusted({required this.item});

${_indent(_codecFor(box.node, box.known, maxDepth: 64))}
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
