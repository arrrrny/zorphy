// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/encode_typeparams.dart: the
// type-parameter encode seam every boundary codec path shares.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _field = BoundaryField(name: 'value', type: 'T');

ZorphyNodeIr _ir({
  required String className,
  bool isSealedRoot = false,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  String discriminatorValue = '',
  ZorphyNodeIr? root,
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
  principalKeyFields: const [],
  replaySafe: null,
  isSyntheticLeaf: false,
  typeParameters: const [],
  root: root,
);

void main() {
  test('a bounded codec guards and advances depth inside collections', () {
    const emitter = BoundaryCodecEmitter(maxDepth: 64);

    final expression = emitter.wireExpression(_field, typeParams: const {'T'});

    // The fallback closure carries the recursion bound as a parameter, checks
    // it on entry, and charges one level per nested collection element, so a
    // self-referencing List/Map throws the structured StateError instead of
    // overflowing the stack.
    expect(expression, contains('Object? encode(Object? e, int depth)'));
    expect(expression, contains('if (depth > maxDepth)'));
    expect(expression, contains('max_depth_exceeded'));
    expect(expression, contains('e.map((e) => encode(e, depth + 1))'));
    expect(expression, contains('encode(value, depth + 1)'));
    expect(expression, contains('encode(v, depth)'));
  });

  test('an unbounded codec keeps the pre-#384 fallback shape', () {
    const emitter = BoundaryCodecEmitter();

    final expression = emitter.wireExpression(_field, typeParams: const {'T'});

    // No maxDepth local is in scope, so the guard and the depth plumbing are
    // absent rather than dead code that would not compile.
    expect(expression, contains('Object? encode(Object? e)'));
    expect(expression, isNot(contains('max_depth_exceeded')));
    expect(expression, contains('e.map(encode)'));
  });

  test('the unbounded fallback names an enum element through EnumName, not the instance name', () {
    const emitter = BoundaryCodecEmitter();

    final expression = emitter.wireExpression(_field, typeParams: const {'T'});

    // The fallback closure's enum arm must route through EnumName so an
    // enhanced enum's own `name` field cannot leak onto the wire (#1449; the
    // same rule #1003 applied to the patch path).
    expect(expression, contains('if (e is Enum) return EnumName(e).name;'));
    expect(expression, isNot(contains('return e.name')));
  });

  test('the bounded fallback emits the exact bound, depth plumbing, guards and map throws', () {
    const emitter = BoundaryCodecEmitter(maxDepth: 64);

    final expression = emitter.wireExpression(_field, typeParams: const {'T'});

    // The bound and the +1 depth are threaded into BOTH archetype arms of the
    // fallback; mutating either the bound or the `+ 1` changes these strings.
    expect(
      expression,
      contains('plain.toWire(depth: depth + 1, maxDepth: maxDepth)'),
    );
    expect(
      expression,
      contains('e.toWire(depth: depth + 1, maxDepth: maxDepth)'),
    );
    // The null guard and the scalar/type guards are emitted exactly, with `||`.
    expect(expression, contains('if (e == null) return null;'));
    expect(
      expression,
      contains('if (e is BigInt || e is Uri) return e.toString();'),
    );
    expect(
      expression,
      contains('if (e is num || e is bool || e is String) return e;'),
    );
    // The map fallback rejects a non-String key, wraps the value, and rejects
    // any other residual value type.
    expect(
      expression,
      contains(
        'throw ArgumentError.value(key, "key", "Unsupported wire map key type")',
      ),
    );
    expect(
      expression,
      contains('return MapEntry(key, encode(value, depth + 1))'),
    );
    expect(
      expression,
      contains(
        'throw ArgumentError.value(e, "value", "Unsupported wire value type")',
      ),
    );
  });

  test('a named encoder is preferred behind a null guard, and the no-encoder path omits it', () {
    const emitter = BoundaryCodecEmitter(maxDepth: 64);

    final withEncoder = emitter.wireExpression(
      _field,
      typeParams: const {'T'},
      encoders: const ['T'],
      encoderNames: const {'T': 'encodeThing'},
    );

    // The encoder branch is emitted and null-guarded; mutating the guard or
    // swapping the branch changes these strings.
    expect(withEncoder, contains('final encoder = encodeThing'));
    expect(withEncoder, contains('if (encoder != null) return encoder(item'));

    // The no-encoder path must NOT take the encoder branch: if the
    // `!hasEncoder` test were inverted, this output would gain the encoder
    // local and the null guard.
    final noEncoder = emitter.wireExpression(_field, typeParams: const {'T'});
    expect(noEncoder, isNot(contains('final encoder')));
    expect(noEncoder, isNot(contains('if (encoder != null)')));
  });

  test('a non-root leaf classifies a root-only sibling through the root walk (L143)', () {
    // $Shape (sealed root) -> $Circle / $Square. $Circle has a field of type
    // $Square, a sibling reachable ONLY via the root walk. Passing the root
    // name but NOT $Square as additional means the root walk is what discovers
    // it: the `root != node` guard must still walk the root.
    final circle0 = _ir(className: r'$Circle');
    final square0 = _ir(className: r'$Square');
    final shape0 = _ir(
      className: r'$Shape',
      isSealedRoot: true,
      children: [circle0, square0],
    );
    final circle = circle0.copyWith(root: shape0);

    final fields = <String, List<BoundaryField>>{
      r'$Shape': const [],
      r'$Circle': const [BoundaryField(name: 'shape', type: r'$Square')],
      r'$Square': const [BoundaryField(name: 'id', type: 'String')],
    };

    final code = ZorphyEmitter().emitSpecs(
      BoundaryCodecEmitter().emitCodec(
        circle,
        fields,
        additionalNodes: {'Shape', 'Circle'},
      ),
    );
    // Correct: the root walk discovers $Square, so `shape` is emitted as a
    // nested Square node (fromWire/toWire). The `root != node` mutant skips
    // the root walk, never learns $Square, and does not emit the nested decode.
    expect(code, contains('Square.fromWire'));
    expect(code, contains('this.shape.toWire'));
  });
}
