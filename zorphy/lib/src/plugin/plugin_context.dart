/// The typed, read-only view of one v3 node a [ZorphyPlugin] inspects.
///
/// A plugin never reaches into the analyzer element or the raw [ZorphyNodeIr]:
/// it reads the archetype, the principal key, the declared fields and the two
/// union predicates through this context, so a third-party transform is typed
/// and deterministic across the entity / value / union / state / intent
/// archetypes (issue #386, ZRP-013).
library;

export '../archetype.dart';

import 'package:zorphy_annotation/zorphy_annotation.dart' show ZorphyMock;

import '../archetype.dart';

/// One field a node declares, as a plugin reads it.
final class PluginField {
  /// The field name, without any `get`/`set` keyword.
  final String name;

  /// The declared type, as source text (`String`, `List<int>`, ...).
  final String type;

  /// Whether the declared type is nullable (`String?`).
  final bool isNullable;

  /// The declared WIRE key for this field (`@ZorphyField(wireName: 'id')`), or
  /// `null` when the wire key is the Dart field name. Mirrors
  /// [ZorphyFieldIr.wireName] so a plugin reads the same fact the codec does.
  final String? wireName;

  /// Whether the declaration carries `@ZorphyField(ignore: true)`: the field
  /// stays a constructor/patch member but is excluded from `toWire`/`fromWire`.
  final bool isIgnored;

  /// Whether the declared type is an `enum` (issue #313).
  final bool isEnum;

  /// Whether the declaration carries `@ZorphyRedacted()`: generated `toString()`
  /// prints `<redacted>` for such a field instead of its value.
  final bool isRedacted;

  /// The field's `@ZorphyMock` seed hint, or `null` when it carries none.
  final ZorphyMock? mockHint;

  /// The top-level type arguments of the declared type, in order — e.g.
  /// `List<Order>` yields `['Order']`, `Map<String, int>` yields
  /// `['String', 'int']`, and a non-generic type yields the empty list.
  /// Derived from the declared type text, matching what a plugin needs to
  /// transform a container's elements.
  final List<String> typeParameters;

  const PluginField({
    required this.name,
    required this.type,
    required this.isNullable,
    this.wireName,
    this.isIgnored = false,
    this.isEnum = false,
    this.isRedacted = false,
    this.mockHint,
    this.typeParameters = const <String>[],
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
  /// [principalKeyFields] for the ordered components).
  final String? principalKey;

  /// The node's identity field names in DECLARATION order — one entry for a
  /// scalar `principalKey: #id`, several for a composite
  /// `principalKey: [#sellerId, #sku]`. Empty outside an entity hierarchy
  /// (issue #843). The authoritative form; [principalKey] is its single-field
  /// convenience alias.
  final List<String> principalKeyFields;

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
    required this.principalKeyFields,
    required this.fields,
    required this.isUnionRoot,
    required this.isUnionVariant,
  });

  @override
  String toString() => '${archetype.name}:$cleanName';
}
