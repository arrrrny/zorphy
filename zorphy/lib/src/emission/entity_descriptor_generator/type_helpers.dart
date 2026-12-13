/// Descriptor interface/type and pointer helpers.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension _EntityDescriptorTypes on EntityDescriptorGenerator {
  /// A node is emittable when it is a non-generic, non-intent entity ROOT — a
  /// standalone entity or a sealed hierarchy root — with a principal key.
  ///
  /// A root's patch is SELF-TYPED: `<Root>Patch implements ZorphyPatch<<Root>>`
  /// and its static `diff` returns `<Root>Patch`, so the descriptor's
  /// `diff`/`applyPatch` type-check at `ZorphyPatch<<Root>>`. A hierarchy LEAF's
  /// patch extends the root patch (`<Leaf>Patch extends <Root>Patch`), so it is
  /// a `ZorphyPatch<<Root>>`, NOT a `ZorphyPatch<<Leaf>>` — a leaf descriptor
  /// could not return one. An abstract intermediate's patch is a typedef with
  /// no reachable static `diff`. Both are excluded; a generic container is
  /// parameterised by the root type it stores anyway. Intents carry no patch.
  bool _emittable(ZorphyNodeIr node) =>
      node.archetype == ArchetypeKind.entity &&
      node.typeParameters.isEmpty &&
      node.superTypes.isEmpty &&
      node.principalKeyFields.isNotEmpty;

  /// The descriptor interface a node's generated class implements.
  ///
  /// [ZorphySingleKeyDescriptor] for the `principalKey: #id` form — it keeps
  /// the scalar accessors — and [ZorphyEntityDescriptor] for a COMPOSITE one,
  /// where those accessors do not exist at all (issue #843).
  String _descriptorInterface(ZorphyNodeIr node) =>
      node.principalKeyFields.length == 1
      ? 'ZorphySingleKeyDescriptor'
      : 'ZorphyCompositeKeyDescriptor';

  /// The descriptor interface a node's generated class implements, type
  /// arguments included.
  ///
  /// A SCALAR identity stays `ZorphySingleKeyDescriptor<Name>`; a composite
  /// one names its generated key record (`ZorphyCompositeKeyDescriptor<Name,
  /// NameKey>`), which is what narrows `decodeKey` to the typed identity
  /// (zorphy#997).
  String _descriptorType(ZorphyNodeIr node) {
    final name = node.cleanName;
    return node.principalKeyFields.length == 1
        ? '${_descriptorInterface(node)}<$name>'
        : '${_descriptorInterface(node)}<$name, ${name}Key>';
  }

  /// The JSON-Pointer expression a key violation reports for [field]: the
  /// `static const String <field>Pointer` the entity class declares when the
  /// allocation names one, else the `'/field'` literal.
  ///
  /// Both spellings are compile-time constants, so the `const FieldViolation(…)`
  /// `validateKey` emits stays const either way (arrrrny/zorphy#802, #803: one
  /// pointer literal per field, and a `$`-bearing name is escaped once, in the
  /// declaration).
  String _pointerOf(
    Map<String, String> pointerConsts,
    String name,
    _DescriptorField field,
  ) {
    final constant = pointerConsts[field.name];
    return constant == null
        ? dartStringLiteral('/${field.name}')
        : '$name.$constant';
  }
}
