// This suite deliberately pins the LEGACY base-descriptor surface restored by
// the #955 shim. The shim is deprecated in favor of the composite-safe API, so
// its use here is the point of the file, not an oversight (issue #962).
// ignore_for_file: deprecated_member_use

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// The base-typed scalar surface a fresh consumer compiles against (issue
/// #955). 3.3.3 moved these members onto [ZorphySingleKeyDescriptor] in a
/// PATCH release; this suite is the mutation gate's kill set for the
/// `ZorphyScalarKeyAccess` shim in `zorphy_annotation`.
void main() {
  const entity = _Entity(id: 'a-1', sku: 's-9');

  test('a scalar identity answers through the base type', () {
    final id = Field<_Entity, Object?>('id', (entity) => entity.id);
    final ZorphyEntityDescriptor<_Entity> descriptor = _Descriptor([id]);

    expect(descriptor.principalKeyField, same(id));
    expect(descriptor.principalKeyOf(entity), 'a-1');
  });

  test('a composite identity is refused by name', () {
    final id = Field<_Entity, Object?>('id', (entity) => entity.id);
    final sku = Field<_Entity, Object?>('sku', (entity) => entity.sku);
    final ZorphyEntityDescriptor<_Entity> descriptor = _Descriptor([id, sku]);

    expect(
      () => descriptor.principalKeyField,
      throwsA(
        isA<UnsupportedError>()
            .having((error) => error.message, 'message', contains('composite'))
            .having((error) => error.message, 'message', contains('id, sku'))
            .having((error) => error.message, 'message', contains('_Entity'))
            .having(
              (error) => error.message,
              'message',
              contains('principalKeyFields / encodeKey / keyDigest'),
            ),
      ),
    );
    expect(
      () => descriptor.principalKeyOf(entity),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('an empty identity is named as empty, never composite', () {
    final ZorphyEntityDescriptor<_Entity> descriptor = _Descriptor(const []);

    expect(
      () => descriptor.principalKeyField,
      throwsA(
        isA<UnsupportedError>()
            .having(
              (error) => error.message,
              'message',
              contains('no principal key'),
            )
            .having(
              (error) => error.message,
              'message',
              isNot(contains('composite')),
            ),
      ),
    );
  });

  test('a null identity value is refused by name, not a TypeError', () {
    final ZorphyEntityDescriptor<_Entity> descriptor = _Descriptor([
      Field<_Entity, Object?>('id', (entity) => null),
    ]);

    expect(
      () => descriptor.principalKeyOf(entity),
      throwsA(
        isA<UnsupportedError>()
            .having((error) => error.message, 'message', contains('id'))
            .having((error) => error.message, 'message', contains('null')),
      ),
    );
  });
}

final class _Entity
    implements ZorphyEntityBase<Object>, ZorphyBoundedWireEncodable {
  const _Entity({required this.id, required this.sku});

  final String id;
  final String sku;

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'id': id,
    'sku': sku,
  };
}

/// A descriptor whose identity is whatever [_keyFields] holds, so one fixture
/// covers both the scalar and the composite branch.
final class _Descriptor implements ZorphyEntityDescriptor<_Entity> {
  @override
  List<ZorphyIndex<_Entity>> get indexes => const <ZorphyIndex<_Entity>>[];

  _Descriptor(this._keyFields);

  final List<Field<_Entity, Object?>> _keyFields;

  @override
  List<Field<_Entity, Object?>> get principalKeyFields => _keyFields;

  @override
  String get typeName => '_Entity';

  @override
  int get schemaVersion => 1;

  @override
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  get migrateWire => null;

  @override
  List<Field<_Entity, Object?>> get fields => _keyFields;

  @override
  ZorphyPatch<_Entity> diff(_Entity previous, _Entity next) =>
      throw UnimplementedError();

  @override
  _Entity applyPatch(_Entity entity, ZorphyPatch<_Entity> patch) =>
      throw UnimplementedError();

  @override
  Map<String, Object?> toWire(_Entity entity) => throw UnimplementedError();

  @override
  ZorphyBoundaryResult<_Entity> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) => throw UnimplementedError();

  @override
  Field<_Entity, Object?>? fieldByPath(String jsonPointer) => null;

  @override
  Set<String> conflictingPaths(
    ZorphyPatch<_Entity> a,
    ZorphyPatch<_Entity> b,
  ) => const {};

  @override
  ZorphyPatch<_Entity> composePatches(
    ZorphyPatch<_Entity> a,
    ZorphyPatch<_Entity> b,
  ) => throw UnimplementedError();

  @override
  Map<String, Object?> encodeKey(_Entity entity) => {'id': entity.id};

  @override
  ZorphyBoundaryResult<Object?> decodeKey(Map<String, Object?> key) =>
      BoundaryOk<Object?>(key['id']);

  @override
  ZorphyBoundaryResult<void> validateKey(_Entity entity) =>
      const BoundaryOk<void>(null);

  @override
  String keyDigest(_Entity entity) => entity.id;

  @override
  Object? keyComponent(_Entity entity, String field) => null;
}
