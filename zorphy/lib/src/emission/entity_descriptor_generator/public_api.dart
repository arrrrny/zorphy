/// The public descriptor/index class entry points.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension EntityDescriptorPublicApi on EntityDescriptorGenerator {
  /// The `static const <Entity>descriptor` field for every emittable entity,
  /// keyed by `className` (`$Product`) — the shape
  /// [PolymorphicClassEmitter]'s `extraFields` map takes.
  ///
  /// A node whose model already declares a member named `descriptor` moves the
  /// registry to `entityDescriptor` (then `$$descriptor`); a node occupying
  /// every candidate gets no descriptor rather than an uncompilable class.
  Map<String, Field> descriptorFields() {
    final result = <String, Field>{};
    for (final node in ir.nodes.values) {
      if (!_emittable(node)) continue;
      final fieldName = _descriptorFieldName(node);
      if (fieldName == null) continue;
      final name = node.cleanName;
      result[node.className] = Field((f) {
        f.name = fieldName;
        f.static = true;
        f.modifier = FieldModifier.constant;
        // A SCALAR identity keeps `principalKeyField`/`principalKeyOf` in its
        // static type; a composite one deliberately does NOT have them, so a
        // caller that assumes a single key fails to compile instead of reading
        // half an identity (issue #843).
        f.type = referType(_descriptorType(node));
        f.assignment = Code('_${name}Descriptor._()');
      });
    }
    return result;
  }

  /// The top-level `_<Entity>Descriptor` class for every emittable entity, as
  /// specs the composer appends to the library fragment.
  List<Spec> descriptorClasses() {
    final specs = <Spec>[];
    for (final node in ir.nodes.values) {
      if (!_emittable(node)) continue;
      if (_descriptorFieldName(node) == null) continue;
      specs.add(_buildDescriptorClass(node));
    }
    return specs;
  }

  /// The top-level `<Entity>Indexes` class for every emittable entity that
  /// declares at least one index (issue #996), as specs the composer appends
  /// after the descriptor classes.
  ///
  /// Each declared index becomes one `static const ZorphyIndex<Entity>`; the
  /// component `ZorphyField<Entity, Object?>` constants are emitted with
  /// static tear-off helpers, so the whole registry is a compile-time constant
  /// (an inline closure would not be) and `descriptor.indexes` can return
  /// `<Entity>Indexes.all` without allocating.
  List<Spec> indexesClasses() {
    final specs = <Spec>[];
    for (final node in ir.nodes.values) {
      if (!_emittable(node)) continue;
      if (node.indexes.isEmpty) continue;
      if (_descriptorFieldName(node) == null) continue;
      specs.add(_buildIndexesClass(node));
    }
    return specs;
  }
}
