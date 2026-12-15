part of '../archetype_composer.dart';

extension _ArchetypeWalkHelpers on ArchetypeComposer {
  /// Every emittable node of [root]'s hierarchy, depth-first pre-order.
  ///
  /// A generic node (and everything below it) is pruned: neither the class
  /// emitter nor the codec declares type parameters, so emitting it would
  /// leave `T` unbound in the generated library. This is the same fail-closed
  /// rule the patch and mock surfaces apply.
  Iterable<ZorphyNodeIr> _walk(ZorphyNodeIr root) sync* {
    if (root.typeParameters.isNotEmpty) return;
    yield root;
    for (final child in root.directSubTypes) {
      yield* _walk(child);
    }
  }

  /// Every node of [root]'s hierarchy that RECEIVES a codec, depth-first
  /// pre-order (ZRP-009, #272; #1060).
  ///
  /// This is [_walk] relaxed for the codec surface only: every emittable node
  /// now emits a codec-parameterized `fromWire`/`toWire` — the generic
  /// concrete LEAF since ZRP-009 (#272), and the generic DISPATCH node since
  /// #1060 (it re-declares the type parameters on the static and forwards the
  /// decoders positionally to the leaf it routes to). A child the class
  /// emitter cannot declare under its parent
  /// ([PolymorphicClassEmitter.isEmittableChild]) is pruned. The lens /
  /// resolver / descriptor surfaces keep using [_walk] and stay fail-closed on
  /// every generic node.
  Iterable<ZorphyNodeIr> _walkCodec(ZorphyNodeIr root) sync* {
    yield root;
    for (final child in root.directSubTypes) {
      if (!PolymorphicClassEmitter.isEmittableChild(child, root)) continue;
      yield* _walkCodec(child);
    }
  }

  /// The bare class name a field's declared type may reference, for the
  /// pruned-node guard: nullability stripped, a `List<T>`'s element and a
  /// `Map<K, V>`'s value unwrapped one level (the shapes `_classify`
  /// recurses into), everything else taken as written.
  String _wireTypeBase(String type) {
    var base = type;
    if (base.endsWith('?')) base = base.substring(0, base.length - 1);
    if (base.startsWith('List<') && base.endsWith('>')) {
      base = base.substring(5, base.length - 1);
    } else if (base.startsWith('Map<') && base.endsWith('>')) {
      final arguments = base.substring(4, base.length - 1).split(', ');
      base = arguments.length == 2 ? arguments[1] : base;
    }
    if (base.endsWith('?')) base = base.substring(0, base.length - 1);
    return base;
  }
}
