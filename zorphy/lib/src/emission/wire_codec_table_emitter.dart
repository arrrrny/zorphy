/// Emits typed wire codec tables for `@ZorphyIntent` and `@ZorphyUnion`
/// families (arrrrny/zorphy#1187).
///
/// A durable journal or reaction bus persists a polymorphic value as a
/// `(typeName, wire)` pair and has to resolve it back. Both pieces already
/// exist per class — `toWire()` writes the map and `fromWire()` validates it —
/// but the mapping between them was a hand-written `switch` in every consumer
/// (`ZfaReactionIntentCodec`, `DayZeroIntentCodec`, the agent reaction codecs).
/// This emitter generates that mapping from the archetype graph instead: for
/// every `@ZorphyIntent` or `@ZorphyUnion` family root it declares
///
/// ```dart
/// final class CartIntentWireCodecs {
///   CartIntentWireCodecs._();
///
///   static final ZorphyWireCodecTable<CartIntent> table =
///       ZorphyWireCodecTable<CartIntent>(<ZorphyWireCodecEntry<CartIntent>>[
///     ZorphyWireCodecEntry<CartIntent>(
///       typeName: 'add_to_cart_intent',
///       matches: (Object? value) => value is AddToCartIntent,
///       encode: (CartIntent value) => value.toWire(),
///       decode: (Map<String, Object?> wire) =>
///           AddToCartIntent.fromWire(wire).valueOrNull,
///     ),
///   ]);
/// }
/// ```
///
/// The entry's type name is the node's wire discriminator value: it is what
/// the encoded map itself carries under the family's discriminator key, so a
/// reader can resolve a persisted map without a second registry. `encode`
/// reuses the leaf's generated `toWire()` through the root's contract, and
/// `decode` reuses the leaf's generated `fromWire()` and folds its
/// `ZorphyBoundaryResult` to `null` on failure — the table never falls back to
/// a dynamic guess.
///
/// What is skipped, and why:
///
/// - **Generic families** ([ZorphyNodeIr.typeParameters] on the root): there is
///   no single reified `Base` type to key the table on.
/// - **Generic leaves**: their `fromWire<T>` re-declares the type parameters
///   and takes one decoder per parameter, which a table entry cannot supply.
/// - **Nodes the emitting library does not declare** ([onlyNodeQualNames]):
///   their codecs live in the sibling library's own part, so a table entry
///   here would reference a member this part does not carry.
/// - **Re-rooted leaves** ([ZorphyNodeIr.isSealedRoot] false): the shared-part
///   builder re-roots each library at its topmost locally-declared node, and
///   only the library owning the family ROOT emits the family table. A leaf's
///   library would otherwise mint a LEAF-named table that fragments the family
///   across parts; with this rule a cross-library family has one table, in the
///   root's library, mapping that library's leaves and failing closed (`null`)
///   for the ones declared elsewhere.
///
/// The output is a PART-FILE BODY, like every other emitter: no directives.
/// The owning library already imports
/// `package:zorphy_annotation/zorphy_annotation.dart`, which declares
/// `ZorphyWireCodecTable` and `ZorphyWireCodecEntry`.
library;

import 'dart:collection';

import 'package:code_builder/code_builder.dart';

import '../parser/polymorphic_ir.dart';

/// Builds the `<Root>WireCodecs` tables of a [PolymorphicIr].
final class WireCodecTableEmitter {
  const WireCodecTableEmitter();

  /// One `<Root>WireCodecs` class per codec-family root that has at least one
  /// locally-declared, non-generic concrete leaf.
  ///
  /// [onlyNodeQualNames], when non-null, restricts the mapped leaves to the
  /// nodes the emitting library declares (the shared-part builder passes its
  /// local node set), exactly like the other per-node top-level surfaces.
  List<Spec> tableSpecs(PolymorphicIr ir, {Set<String>? onlyNodeQualNames}) => [
    for (final root in _tableRoots(ir, onlyNodeQualNames))
      _tableClass(root, _concreteLeaves(root, onlyNodeQualNames)),
  ];

  /// The top-level class names [tableSpecs] declares for [ir].
  ///
  /// The composer's top-level name-collision guard reads exactly this set, so
  /// a model class named `<Root>WireCodecs` is refused at generation instead
  /// of becoming a `duplicate_definition` in the emitted part.
  Iterable<String> tableClassNames(
    PolymorphicIr ir, {
    Set<String>? onlyNodeQualNames,
  }) => _tableRoots(
    ir,
    onlyNodeQualNames,
  ).map((root) => '${root.cleanName}WireCodecs');

  /// The family roots that emit a table, in IR order.
  ///
  /// Only the library that owns the family ROOT emits it
  /// ([ZorphyNodeIr.isSealedRoot]): a re-rooted leaf would mint a leaf-named
  /// table, and the family would be fragmented across parts with no table
  /// owning the whole. The leaf filter then keeps every mapped entry
  /// referenceable from this part.
  Iterable<ZorphyNodeIr> _tableRoots(
    PolymorphicIr ir,
    Set<String>? onlyNodeQualNames,
  ) sync* {
    for (final root in ir.roots) {
      if (!_isCodecFamily(root)) continue;
      if (!root.isSealedRoot) continue;
      // A generic family has no single reified Base type for the table.
      if (root.typeParameters.isNotEmpty) continue;
      if (_concreteLeaves(root, onlyNodeQualNames).isEmpty) continue;
      yield root;
    }
  }

  /// Whether [root] is one of the two families this emitter maps: an intent
  /// hierarchy or a union (a `@ZorphyUnion` lowers to [ArchetypeKind.value]
  /// with [ZorphyNodeIr.isUnion] set).
  bool _isCodecFamily(ZorphyNodeIr root) =>
      root.archetype == ArchetypeKind.intent || root.isUnion;

  /// Every concrete, non-generic leaf below [root] that the emitting library
  /// can name, depth-first in declaration order.
  ///
  /// The walk descends through generic intermediates (a non-generic leaf may
  /// still sit below one) but never past a concrete leaf: nothing extends it.
  List<ZorphyNodeIr> _concreteLeaves(
    ZorphyNodeIr root,
    Set<String>? onlyNodeQualNames,
  ) {
    final leaves = <ZorphyNodeIr>[];
    final seen = <String>{};
    final stack = ListQueue<ZorphyNodeIr>()..add(root);
    while (stack.isNotEmpty) {
      final node = stack.removeFirst();
      // Identity across libraries is the qualified name; a hand-built IR may
      // carry none, where the class name is the only identity there is.
      final identity = node.qualifiedName.isEmpty
          ? node.className
          : node.qualifiedName;
      if (!seen.add(identity)) continue;
      if (node.isConcreteLeaf) {
        if (node.typeParameters.isNotEmpty) continue;
        if (onlyNodeQualNames != null &&
            !onlyNodeQualNames.contains(node.qualifiedName)) {
          continue;
        }
        leaves.add(node);
        continue;
      }
      // Depth-first in declaration order: pushing the children reversed onto
      // the front visits the first-declared child (and its whole subtree)
      // before its later siblings.
      for (final child in node.directSubTypes.reversed) {
        stack.addFirst(child);
      }
    }
    return leaves;
  }

  /// The `<Root>WireCodecs` class carrying the static [table] field.
  ///
  /// `final class` plus a private constructor: the class is a namespace for
  /// one value, never instantiated.
  Class _tableClass(ZorphyNodeIr root, List<ZorphyNodeIr> leaves) {
    final base = root.cleanName;
    return Class((c) {
      c
        ..name = '${root.cleanName}WireCodecs'
        ..modifier = ClassModifier.final$
        ..constructors.add(Constructor((k) => k..name = '_'))
        ..fields.add(
          Field((f) {
            f
              ..name = 'table'
              ..type = refer('ZorphyWireCodecTable<$base>')
              ..modifier = FieldModifier.final$
              ..static = true
              ..assignment = refer('ZorphyWireCodecTable<$base>').call([
                literalList([
                  for (final leaf in leaves) _entry(leaf, base),
                ], refer('ZorphyWireCodecEntry<$base>')),
              ]).code;
          }),
        );
    });
  }

  /// One `ZorphyWireCodecEntry<Base>` for [leaf].
  Expression _entry(ZorphyNodeIr leaf, String base) {
    final name = leaf.cleanName;
    return refer('ZorphyWireCodecEntry<$base>').call([], {
      'typeName': literalString(leaf.discriminatorValue),
      'matches': _closure('value', 'Object?', 'value is $name'),
      'encode': _closure('value', base, 'value.toWire()'),
      'decode': _closure(
        'wire',
        'Map<String, Object?>',
        '$name.fromWire(wire).valueOrNull',
      ),
      // #1451 item 6: the violation-preserving decode. It returns the leaf's
      // `ZorphyBoundaryResult` (so a rejected wire keeps its FieldViolations
      // instead of collapsing to null) and forwards the optional recursion
      // policy (mode/maxDepth) to the leaf's generated fromWire, which
      // accepts them (issue #384).
      'decodeResult': _decodeResultClosure(name),
    });
  }

  /// The `decodeResult` closure: `(wire, {mode, maxDepth}) =>
  /// Leaf.fromWire(wire, mode: mode ?? tolerant, maxDepth: maxDepth ?? 64)`,
  /// returning the leaf's boundary result with its violations intact.
  Expression _decodeResultClosure(String name) {
    return Method((m) {
      m
        ..lambda = true
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = 'wire'
              ..type = refer('Map<String, Object?>');
          }),
        )
        ..optionalParameters.addAll([
          Parameter((p) {
            p
              ..name = 'mode'
              ..type = refer('ZorphyWireMode?')
              ..named = true;
          }),
          Parameter((p) {
            p
              ..name = 'maxDepth'
              ..type = refer('int?')
              ..named = true;
          }),
        ]);
      m.body = Code(
        '$name.fromWire('
        'wire, '
        'mode: mode ?? ZorphyWireMode.tolerant, '
        'maxDepth: maxDepth ?? 64)',
      );
    }).closure;
  }

  /// A single-parameter lambda closure, e.g.
  /// `(Map<String, Object?> wire) => AddToCartIntent.fromWire(wire).valueOrNull`.
  Expression _closure(String parameter, String type, String body) {
    return Method((m) {
      m
        ..lambda = true
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = parameter
              ..type = refer(type);
          }),
        )
        ..body = Code(body);
    }).closure;
  }
}
