/// The typed, read-only view of one v3 node a [ZorphyPlugin] inspects.
///
/// A plugin never reaches into the analyzer element or the raw [ZorphyNodeIr]:
/// it reads the archetype, the principal key, the declared fields and the two
/// union predicates through this context, so a third-party transform is typed
/// and deterministic across the entity / value / union / state / intent
/// archetypes (issue #386, ZRP-013).
library;

export '../archetype.dart';

import '../archetype.dart';

/// One field a node declares, as a plugin reads it.
final class PluginField {
  /// The field name, without any `get`/`set` keyword.
  final String name;

  /// The declared type, as source text (`String`, `List<int>`, ...).
  final String type;

  /// Whether the declared type is nullable (`String?`).
  final bool isNullable;

  const PluginField({
    required this.name,
    required this.type,
    required this.isNullable,
  });

  @override
  String toString() => '$type${isNullable ? '?' : ''} $name';
}

/// The typed, immutable snapshot of one node handed to a [ZorphyPlugin].
final class PluginContext {
  /// The archetype the node was declared with.
  final ZorphyArchetype archetype;

  /// The node's generated class name (`Status`), prefixes stripped.
  final String cleanName;

  /// The identity field name when the node has a SCALAR identity, or `null`
  /// when it is outside an entity hierarchy or its identity is COMPOSITE
  /// (`principalKey: [#sellerId, #sku]` has no single field name — read
  /// `ZorphyNodeIr.principalKeyFields` for the ordered components).
  final String? principalKey;

  /// The fields this node declares itself, in declaration order.
  final List<PluginField> fields;

  /// Whether this node is the sealed root of a `@ZorphyUnion` hierarchy.
  final bool isUnionRoot;

  /// Whether this node is a variant of a `@ZorphyUnion` hierarchy.
  final bool isUnionVariant;

  const PluginContext({
    required this.archetype,
    required this.cleanName,
    required this.principalKey,
    required this.fields,
    required this.isUnionRoot,
    required this.isUnionVariant,
  });

  @override
  String toString() => '${archetype.name}:$cleanName';
}
