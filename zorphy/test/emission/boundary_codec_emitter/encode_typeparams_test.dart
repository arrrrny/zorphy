// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/encode_typeparams.dart: the
// type-parameter encode seam every boundary codec path shares.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';

const _field = BoundaryField(name: 'value', type: 'T');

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

  test('the bounded fallback emits each exact guard line (#1303)', () {
    const emitter = BoundaryCodecEmitter(maxDepth: 64);
    final expression = emitter.wireExpression(_field, typeParams: const {'T'});
    expect(
      expression,
      contains('plain.toWire(depth: depth + 1, maxDepth: maxDepth)'),
    );
    expect(
      expression,
      contains('e.toWire(depth: depth + 1, maxDepth: maxDepth)'),
    );
    expect(expression, contains('if (e == null) return null;'));
    expect(
      expression,
      contains('if (e is BigInt || e is Uri) return e.toString();'),
    );
    expect(
      expression,
      contains('if (e is num || e is bool || e is String) return e;'),
    );
    expect(
      expression,
      contains(
        'throw ArgumentError.value(key, "key", "Unsupported wire map key type");',
      ),
    );
    expect(
      expression,
      contains('return MapEntry(key, encode(value, depth + 1));'),
    );
    expect(
      expression,
      contains(
        'throw ArgumentError.value(e, "value", "Unsupported wire value type");',
      ),
    );
  });

  test('an injected encoder takes the encoder path (#1303)', () {
    const emitter = BoundaryCodecEmitter(maxDepth: 64);
    final expression = emitter.wireExpression(
      _field,
      typeParams: const {'T'},
      encoders: const ['T'],
    );
    expect(expression, contains('final encoder ='));
    expect(expression, contains('if (encoder != null) return encoder(item'));
  });
}
