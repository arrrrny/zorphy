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
    principalKeyFields: node.principalKeyFields,
    fields: List.unmodifiable(
      node.fields.map((field) {
        final type = concreteTypeName(field.type);
        return PluginField(
          name: field.name,
          type: type,
          isNullable: field.emitsQuestionMark,
          wireName: field.wireName,
          isIgnored: field.isIgnored,
          isEnum: field.isEnum,
          isRedacted: field.isRedacted,
          mockHint: field.mockHint,
          typeParameters: _typeArguments(type),
        );
      }),
    ),
    isUnionRoot: isUnion && node.isSealedRoot,
    isUnionVariant: isUnion && !node.isSealedRoot,
  );
}

/// The top-level type arguments of [type], in order — `List<Order>` yields
/// `['Order']`, `Map<String, int>` yields `['String', 'int']`, a nested
/// `List<Map<String, int>>` yields `['Map<String, int>']` (the outer argument
/// kept whole), and a non-generic type yields the empty list. Splits on
/// top-level commas only, so nested generics stay intact.
List<String> _typeArguments(String type) {
  final open = type.indexOf('<');
  if (open < 0) return const <String>[];

  var depth = 0;
  var close = -1;
  for (var i = open; i < type.length; i++) {
    switch (type[i]) {
      case '<':
        depth++;
        break;
      case '>':
        depth--;
        if (depth == 0) {
          close = i;
          break;
        }
    }
    if (close >= 0) break;
  }
  if (close < 0) return const <String>[];

  final inner = type.substring(open + 1, close);
  final args = <String>[];
  var argDepth = 0;
  var start = 0;
  for (var i = 0; i < inner.length; i++) {
    switch (inner[i]) {
      case '<':
        argDepth++;
        break;
      case '>':
        argDepth--;
        break;
      case ',':
        if (argDepth == 0) {
          args.add(inner.substring(start, i).trim());
          start = i + 1;
        }
        break;
    }
  }
  args.add(inner.substring(start).trim());
  return List.unmodifiable(args.where((a) => a.isNotEmpty));
}
