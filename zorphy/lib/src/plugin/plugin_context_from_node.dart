/// IR-native construction of a [PluginContext], kept OUT of the public
/// plugin barrel.
///
/// [PluginContext] is public API, so a factory on it that takes [ZorphyNodeIr]
/// would name an internal `src/` type in the exported surface (issue #1113).
/// A plugin never needs this constructor — it receives a context from the
/// pipeline; the conversion is a test seam, so it lives in a `src/` library the
/// barrel does not export and tests import directly.
library;

import '../emission/emission_name_helpers.dart';
import '../parser/polymorphic_ir.dart';
import 'plugin_context.dart';

/// Builds a [PluginContext] from a resolved [node].
///
/// The union is detected from [ZorphyNodeIr.isUnion] (the only faithful
/// signal — a union lowers to the value archetype), and the root/variant
/// split from the node's position in its hierarchy.
PluginContext pluginContextFromNode(ZorphyNodeIr node) {
  final isUnion = node.isUnion;
  return PluginContext(
    archetype: switch (node.archetype) {
      ArchetypeKind.entity => ZorphyArchetype.entity,
      ArchetypeKind.state => ZorphyArchetype.state,
      ArchetypeKind.intent => ZorphyArchetype.intent,
      ArchetypeKind.value =>
        isUnion ? ZorphyArchetype.union : ZorphyArchetype.value,
    },
    cleanName: node.cleanName,
    principalKey: node.principalKey,
    fields: List.unmodifiable(
      node.fields.map(
        (field) => PluginField(
          name: field.name,
          type: concreteTypeName(field.type),
          isNullable: field.emitsQuestionMark,
        ),
      ),
    ),
    isUnionRoot: isUnion && node.isSealedRoot,
    isUnionVariant: isUnion && !node.isSealedRoot,
  );
}
