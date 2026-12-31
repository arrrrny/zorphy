/// Visible-field lookup and naming.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension _EntityDescriptorFields on EntityDescriptorGenerator {
  /// The node's whole visible payload — own fields first, then each ancestor's,
  /// the first declaration of a name winning (a covariant redeclaration keeps
  /// the leaf's narrowed type). Every entry names a real getter on [node], so
  /// the emitted extractor closures compile.
  List<_DescriptorField> _visibleFields(ZorphyNodeIr node) {
    final seen = <String>{};
    final fields = <_DescriptorField>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (!seen.add(field.name)) continue;
        fields.add(
          _DescriptorField(
            name: field.name,
            type: concreteTypeName(
              field.emitsQuestionMark ? '${field.type}?' : field.type,
            ),
          ),
        );
      }
    }
    return fields;
  }

  /// The static descriptor field name, or `null` when no candidate is free.
  ///
  /// The family fallback follows the archetype: an entity payload keeps
  /// `entityDescriptor`, a value payload takes `valueDescriptor` (the same
  /// pattern the intent emitter applies with `intentDescriptor`).
  String? _descriptorFieldName(ZorphyNodeIr node) {
    final taken = <String>{
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final field in owner.fields) field.name,
      // A computed getter is an instance member of the class (issue #972), so
      // the static descriptor field may not take its name.
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final getter in owner.computedGetters) getter.name,
      // A forwarded user member or variant factory is a static member of the
      // class, so the static descriptor field may not take its name (review
      // finding on arrrrny/zorphy#1702) — it would otherwise be declared
      // twice and the generated part would not compile.
      for (final member in node.userMembers) member.name,
      for (final factory in node.variantFactories) factory.name,
    };
    final family = node.archetype == ArchetypeKind.value
        ? 'valueDescriptor'
        : 'entityDescriptor';
    for (final candidate in ['descriptor', family, r'$$descriptor']) {
      if (!taken.contains(candidate)) return candidate;
    }
    return null;
  }
}
