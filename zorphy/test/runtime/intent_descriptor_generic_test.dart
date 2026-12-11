// Fast runtime coverage for the generic descriptor surface of `IntentEmitter`
// (arrrrny/zorphy#998).
//
// The mutation sweep grades `lib/src/emitters/intent_emitter.dart` through
// `test/runtime`, cheapest suite first. The analyzer-backed evaluated suite
// carries the end-to-end proof, but it is tagged `analyzer` and only runs for
// the survivors of the cheap leg, so every decision the descriptor makes about
// a generic leaf is pinned here against a hand-built IR that needs no
// analyzer. The assertions quote the formatted fragment exactly: a mutation
// that reorders arguments, clears a violation list or flips a guard changes
// these strings and fails here.

import 'package:test/test.dart';
import 'package:zorphy/src/emitters/intent_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  required String cleanName,
  required String discriminatorValue,
  bool isSealedRoot = false,
  bool isConcreteLeaf = false,
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<String> typeParameters = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: cleanName,
  qualifiedName: 'lib#$cleanName',
  archetype: ArchetypeKind.intent,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: !isSealedRoot && !isConcreteLeaf,
  isConcreteLeaf: isConcreteLeaf,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: directSubTypes,
  discriminatorKey: 'kind',
  discriminatorValue: discriminatorValue,
  replaySafe: true,
  intentName: cleanName,
  typeParameters: typeParameters,
  fields: fields,
);

/// The emitted fragment of [root]'s hierarchy, whitespace-flattened.
String _emit(ZorphyNodeIr root) {
  final nodes = <String, ZorphyNodeIr>{};
  void collect(ZorphyNodeIr node) {
    if (nodes.containsKey(node.qualifiedName)) return;
    nodes[node.qualifiedName] = node;
    for (final child in node.directSubTypes) {
      collect(child);
    }
  }

  collect(root);
  final ir = PolymorphicIr(nodes: nodes, roots: [root], diagnostics: const []);
  return IntentEmitter().emitIntents(ir).replaceAll(RegExp(r'\s+'), ' ');
}

/// A sealed root with one generic leaf.
ZorphyNodeIr _genericLeafRoot() {
  final box = _node(
    className: r'$BoxIntent',
    cleanName: 'BoxIntent',
    discriminatorValue: 'box_intent',
    isConcreteLeaf: true,
    typeParameters: const ['T'],
    fields: const [ZorphyFieldIr(name: 'item', type: 'T')],
  );
  return _node(
    className: r'$ProductIntent',
    cleanName: 'ProductIntent',
    discriminatorValue: 'product_intent',
    isSealedRoot: true,
    directSubTypes: [box],
  );
}

void main() {
  test('a generic leaf descriptor binds its decoder and the root routes', () {
    final flat = _emit(_genericLeafRoot());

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
    // The const registry cannot name the type parameter, so it instantiates
    // the descriptor at the parameter's bound.
    expect(
      flat,
      contains(
        '_BoxIntentDescriptor<Object?>._( '
        'const <Type, Object? Function(Object?)>{}, );',
      ),
    );
    // The static field cannot name `T`, but it must not erase it either: its
    // type is the leaf parameterized at the bound the descriptor instantiates.
    expect(
      flat,
      contains(
        'static const ZorphyIntentDescriptor<BoxIntent<Object?>> descriptor = '
        '_BoxIntentDescriptor<Object?>._(',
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
  });

  test('a generic descriptor carries the decoders field and constructor', () {
    final flat = _emit(_genericLeafRoot());
    expect(
      flat,
      contains(
        'const _ProductIntentDescriptor._( '
        'Map<Type, Object? Function(Object?)> this._decoders, );',
      ),
    );
    expect(
      flat,
      contains('final Map<Type, Object? Function(Object?)> _decoders;'),
    );
    expect(flat, contains('return fromWireWith(raw, _decoders);'));
  });

  test('a non-generic descriptor carries no decoders surface', () {
    final leaf = _node(
      className: r'$InspectIntent',
      cleanName: 'InspectIntent',
      discriminatorValue: 'inspect_intent',
      isConcreteLeaf: true,
    );
    final root = _node(
      className: r'$PlainIntent',
      cleanName: 'PlainIntent',
      discriminatorValue: 'plain_intent',
      isSealedRoot: true,
      directSubTypes: [leaf],
    );
    final flat = _emit(root);
    expect(flat, contains('const _InspectIntentDescriptor._();'));
    expect(
      flat,
      contains(
        'return fromWireWith(raw, '
        'const <Type, Object? Function(Object?)>{});',
      ),
    );
    expect(flat, isNot(contains('_decoders')));
    expect(flat, isNot(contains('descriptorFor')));
  });

  test(
    'a missing decoder names the type parameter at the leaf and the route',
    () {
      final flat = _emit(_genericLeafRoot());
      expect(flat, contains('if (decodeT == null) {'));
      // The route's violation points at the discriminator it read.
      expect(
        flat,
        contains(
          "FieldViolation( path: '/kind', expected: 'a decoder for T', "
          "actual: 'none', ),",
        ),
      );
      // The leaf's own check has no discriminator to blame.
      expect(
        flat,
        contains(
          "FieldViolation( path: '/', expected: 'a decoder for T', "
          "actual: 'none', ),",
        ),
      );
    },
  );

  test('a payload type parameter is adapted to the codec decoder contract', () {
    final flat = _emit(_genericLeafRoot());
    expect(flat, contains('final decodeT = decoders[T];'));
    // The whole adapter signature is pinned: the intent's own static carries
    // the same `64` default, so asserting the bare default proves nothing
    // about the adapter's copy.
    expect(
      flat,
      contains(
        'ZorphyBoundaryResult<T> boundT( Map<String, Object?> wire, { '
        'ZorphyWireMode mode = ZorphyWireMode.tolerant, int depth = 0, '
        'int maxDepth = 64, }) {',
      ),
    );
    expect(flat, contains('if (value is T) return BoundaryOk<T>(value);'));
    expect(flat, contains('on Object catch (error)'));
    // A wrong value and a thrown decoder both answer a T-violation, never an
    // uncaught cast.
    expect(
      flat,
      contains(
        "violations: <FieldViolation>[ FieldViolation( path: '/', "
        "expected: 'T', actual: value.runtimeType.toString(), ), ],",
      ),
    );
    expect(
      flat,
      contains(
        "violations: <FieldViolation>[ FieldViolation( path: '/', "
        "expected: 'T', actual: error.runtimeType.toString(), ), ],",
      ),
    );
  });

  test('the route goes through the leaf factory when it exists', () {
    final flat = _emit(_genericLeafRoot());
    expect(
      flat,
      contains(
        'return BoxIntent.descriptorFor<T>('
        'decodeT: (wire) => decodeT(wire) as T) .fromWire(raw)',
      ),
    );
  });

  test(
    'the route calls the static when the leaf occupies both registry names',
    () {
      final crowded = _node(
        className: r'$CrowdedIntent',
        cleanName: 'CrowdedIntent',
        discriminatorValue: 'crowded_intent',
        isConcreteLeaf: true,
        typeParameters: const ['T'],
        fields: const [
          ZorphyFieldIr(name: 'descriptor', type: 'String'),
          ZorphyFieldIr(name: 'intentDescriptor', type: 'String'),
        ],
      );
      final root = _node(
        className: r'$CrowdedRoot',
        cleanName: 'CrowdedRoot',
        discriminatorValue: 'crowded_root',
        isSealedRoot: true,
        directSubTypes: [crowded],
      );
      final flat = _emit(root);
      expect(
        flat,
        contains('return CrowdedIntent.fromWire<T>( raw, boundT, )'),
      );
      expect(flat, isNot(contains('CrowdedIntent.descriptorFor')));
    },
  );

  test('a bounded type parameter is read from the declaration', () {
    final box = _node(
      className: r'$NumBoxIntent',
      cleanName: 'NumBoxIntent',
      discriminatorValue: 'num_box_intent',
      isConcreteLeaf: true,
      typeParameters: const ['T extends num'],
    );
    final root = _node(
      className: r'$NumProductIntent',
      cleanName: 'NumProductIntent',
      discriminatorValue: 'num_product_intent',
      isSealedRoot: true,
      directSubTypes: [box],
    );
    final flat = _emit(root);
    // A wrong offset into `' extends '` yields a nonsense bound (or throws),
    // never `num`; the registry and the factory both prove the split.
    expect(
      flat,
      contains(
        'static const ZorphyIntentDescriptor<NumBoxIntent<num>> descriptor = '
        '_NumBoxIntentDescriptor<num>._(',
      ),
    );
    expect(
      flat,
      contains(
        'static ZorphyIntentDescriptor<NumBoxIntent<T>> '
        'descriptorFor<T extends num>({ required T Function(Object?) decodeT, })',
      ),
    );
    expect(
      flat,
      contains(
        'return _NumBoxIntentDescriptor<T>._('
        '<Type, Object? Function(Object?)>{ T: decodeT, });',
      ),
    );
  });

  test('a generic dispatch node answers the error it cannot route', () {
    final load = _node(
      className: r'$LoadIntent',
      cleanName: 'LoadIntent',
      discriminatorValue: 'load_intent',
      isConcreteLeaf: true,
      typeParameters: const ['T'],
    );
    final container = _node(
      className: r'$ContainerIntent',
      cleanName: 'ContainerIntent',
      discriminatorValue: 'container_intent',
      isSealedRoot: true,
      typeParameters: const ['T'],
      directSubTypes: [load],
    );
    final flat = _emit(container);
    expect(
      flat,
      contains(
        "return BoundaryErr<ContainerIntent<T>>( targetType: "
        "'ContainerIntent', violations: <FieldViolation>[ FieldViolation( "
        "path: '/kind', expected: 'String (one of: load_intent)', "
        'actual: _boundaryDescribe(tag), ), ], );',
      ),
    );
  });
}
