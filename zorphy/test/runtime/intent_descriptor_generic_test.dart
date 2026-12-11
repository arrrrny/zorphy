// Fast runtime coverage for the generic descriptor surface of `IntentEmitter`
// (arrrrny/zorphy#998).
//
// The mutation sweep grades `lib/src/emitters/intent_emitter.dart` through
// `test/runtime`, cheapest suite first. The analyzer-backed evaluated suite
// carries the end-to-end proof, but it is tagged `analyzer` and only runs for
// the survivors of the cheap leg, so every decision the descriptor makes about
// a generic leaf is pinned here against a hand-built IR that needs no
// analyzer.

import 'package:test/test.dart';
import 'package:zorphy/src/emitters/intent_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf({
  List<String> typeParameters = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: r'$BoxIntent',
  cleanName: 'BoxIntent',
  archetype: ArchetypeKind.intent,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'box_intent',
  replaySafe: true,
  intentName: 'BoxIntent',
  typeParameters: typeParameters,
  fields: fields,
);

ZorphyNodeIr _root(ZorphyNodeIr leaf) => ZorphyNodeIr(
  className: r'$ProductIntent',
  cleanName: 'ProductIntent',
  archetype: ArchetypeKind.intent,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: false,
  superTypes: const [],
  directSubTypes: [leaf],
  allConcreteLeaves: [leaf],
  discriminatorKey: 'kind',
  discriminatorValue: 'product_intent',
  replaySafe: false,
  intentName: 'ProductIntent',
);

String _emit(ZorphyNodeIr leaf) {
  final root = _root(leaf);
  final ir = PolymorphicIr(
    nodes: {root.qualifiedName: root, leaf.qualifiedName: leaf},
    roots: [root],
    diagnostics: const [],
  );
  return IntentEmitter().emitIntents(ir).replaceAll(RegExp(r'\s+'), ' ');
}

void main() {
  test('a generic leaf descriptor binds its decoder and the root routes', () {
    final flat = _emit(_leaf(typeParameters: ['T']));

    // The descriptor is generic on BOTH sides: the leaf that decodes and the
    // root that routes by discriminator.
    expect(
      flat,
      contains(
        'class _BoxIntentDescriptor<T> implements '
        'ZorphyIntentDescriptor<BoxIntent<T>>',
      ),
    );
    expect(
      flat,
      contains(
        'class _ProductIntentDescriptor<T> implements '
        'ZorphyIntentDescriptor<ProductIntent>',
      ),
    );
    expect(
      flat,
      contains(
        'static ZorphyIntentDescriptor<BoxIntent<T>> descriptorFor<T>({ '
        'required T Function(Object?) decodeT, })',
      ),
    );
    expect(
      flat,
      contains(
        'static ZorphyIntentDescriptor<ProductIntent> descriptorFor<T>({ '
        'required T Function(Object?) decodeT, })',
      ),
    );
    expect(flat, contains("if (tag == 'box_intent')"));
    expect(flat, contains("expected: 'a decoder for T'"));
    expect(flat, contains('return BoxIntent.fromWire<T>(raw, boundT);'));
    // The const registry cannot name the type parameter, so it instantiates
    // the descriptor at the parameter's bound.
    expect(
      flat,
      contains(
        'static const ZorphyIntentDescriptor<BoxIntent> descriptor = '
        '_BoxIntentDescriptor<Object?>._(',
      ),
    );
    expect(
      flat,
      contains(
        '_BoxIntentDescriptor<Object?>._( '
        'const <Type, Object? Function(Object?)>{}, );',
      ),
    );
  });

  test('a bounded type parameter keeps its bound in the factory and the '
      'registry', () {
    final flat = _emit(_leaf(typeParameters: ['T extends num']));

    expect(
      flat,
      contains(
        'static ZorphyIntentDescriptor<BoxIntent<T>> '
        'descriptorFor<T extends num>({ required T Function(Object?) '
        'decodeT, })',
      ),
    );
    expect(
      flat,
      contains('_BoxIntentDescriptor<num>._('),
      reason: 'the registry instantiates at the declared bound',
    );
  });

  test('a payload type parameter is adapted to the codec decoder contract', () {
    final flat = _emit(
      _leaf(
        typeParameters: ['T'],
        fields: const [ZorphyFieldIr(name: 'item', type: 'T')],
      ),
    );

    // The plain decoder is presence-checked, wrapped into the codec's
    // `ZorphyBoundaryResult<T> Function(raw, {mode, depth, maxDepth})`, and a
    // wrong or thrown value becomes a BoundaryErr rather than an uncaught
    // cast.
    expect(flat, contains('final decodeT = decoders[T];'));
    expect(flat, contains('if (value is T) return BoundaryOk<T>(value);'));
    expect(flat, contains('on Object catch (error)'));
  });
}
