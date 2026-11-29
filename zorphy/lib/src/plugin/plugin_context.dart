/// The typed, read-only view of one v3 node a [ZorphyPlugin] inspects.
///
/// A plugin never reaches into the analyzer element or the raw [ZorphyNodeIr]:
/// it reads the archetype, the principal key, the declared fields and the two
/// union predicates through this context, so a third-party transform is typed
/// and deterministic across the entity / value / union / state / intent
/// archetypes (issue #386, ZRP-013).
library;

import '../emission/emission_name_helpers.dart';
import '../parser/polymorphic_ir.dart';

/// The v3 archetype a node was declared with, as a plugin sees it.
///
/// This is the plugin-facing mirror of [ArchetypeKind] with the union kept
/// distinct: a `@ZorphyUnion` lowers to [ArchetypeKind.value] internally, but a
/// plugin must be able to tell a union from a plain `@ZorphyValue` — so the
/// union is surfaced as [union] here, resolved from [ZorphyNodeIr.isUnion].
enum ZorphyArchetype {
  /// `@ZorphyEntity`.
  entity,

  /// `@ZorphyValue` (a plain value object, NOT a union).
  value,

  /// `@ZorphyUnion` — a closed set of value variants.
  union,

  /// `@ZorphyState`.
  state,

  /// `@ZorphyIntent`.
  intent,
}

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

  /// The inherited identity field name, or `null` outside an entity hierarchy.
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

  /// Builds a context from a resolved [node].
  ///
  /// The union is detected from [ZorphyNodeIr.isUnion] (the only faithful
  /// signal — a union lowers to the value archetype), and the root/variant
  /// split from the node's position in its hierarchy.
  factory PluginContext.fromNode(ZorphyNodeIr node) {
    final isUnion = node.isUnion;
    return PluginContext(
      archetype: switch (node.archetype) {
        ArchetypeKind.entity => ZorphyArchetype.entity,
        ArchetypeKind.state => ZorphyArchetype.state,
        ArchetypeKind.intent => ZorphyArchetype.intent,
        ArchetypeKind.value =>
          isUnion ? ZorphyArchetype.union : ZorphyArchetype.value,
      },
      cleanName: concreteTypeName(node.cleanName),
      principalKey: node.principalKey,
      fields: List.unmodifiable(
        node.fields.map(
          (field) => PluginField(
            name: field.name,
            type: concreteTypeName(field.type),
            isNullable: field.isNullable,
          ),
        ),
      ),
      isUnionRoot: isUnion && node.isSealedRoot,
      isUnionVariant: isUnion && !node.isSealedRoot,
    );
  }

  @override
  String toString() => '${archetype.name}:$cleanName';
}
