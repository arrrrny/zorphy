// Paired test for
// zorphy_annotation/lib/src/zorphy_entity_descriptor/key_and_value_descriptors.dart:
// the ZorphyValueDescriptor bound widened from ZorphyValueBase to
// ZorphyPolymorphicBase so a @ZorphyUnion root (a ZorphyUnionBase, never a
// ZorphyValueBase) can carry a static descriptor (arrrrny/zorphy#1700).
//
// Red before the widening: `ZorphyValueDescriptor<T extends ZorphyValueBase>`
// rejected a ZorphyUnionBase type argument; the widening to
// ZorphyPolymorphicBase is what makes the assignment below compile.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// A union root: a ZorphyUnionBase, deliberately NOT a ZorphyValueBase.
final class _UnionRoot implements ZorphyUnionBase {
  const _UnionRoot();
}

final class _UnionRootDescriptor implements ZorphyValueDescriptor<_UnionRoot> {
  const _UnionRootDescriptor();

  @override
  String get typeName => '_UnionRoot';

  @override
  List<ZorphyDescriptorField<_UnionRoot, Object?>> get fields => const [];

  @override
  Map<String, Object?> toWire(_UnionRoot entity) => const {};

  @override
  ZorphyBoundaryResult<_UnionRoot> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) => const BoundaryOk<_UnionRoot>(_UnionRoot());

  @override
  ZorphyDescriptorField<_UnionRoot, Object?>? fieldByPath(String jsonPointer) =>
      null;
}

void main() {
  test('a ZorphyUnionBase type argument satisfies the widened bound', () {
    // The widened bound is ZorphyPolymorphicBase (not ZorphyValueBase), so a
    // union root — a ZorphyUnionBase, never a ZorphyValueBase — is a legal
    // ZorphyValueDescriptor type argument. Before the widening this
    // declaration did not compile.
    const ZorphyValueDescriptor<_UnionRoot> descriptor = _UnionRootDescriptor();

    expect(descriptor, isA<ZorphyValueDescriptor<_UnionRoot>>());
    expect(descriptor.typeName, '_UnionRoot');
    // The widening did not reopen the entity family: a value descriptor is
    // still not an entity descriptor.
    expect(descriptor, isNot(isA<ZorphyEntityDescriptor>()));
  });
}
