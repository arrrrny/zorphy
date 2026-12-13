import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// The lockstep surface this file pins is the one a FRESH consumer of the
/// published package compiles against: a generic function typed on
/// [ZorphyEntityDescriptor] that reads the scalar principal-key accessors.
///
/// 3.3.3 moved those members onto [ZorphySingleKeyDescriptor] in a patch
/// release, so this exact shape stopped compiling downstream (issue #955).
/// The call sites are deliberately written against the BASE type — that is
/// what makes the file a compile-time gate: if the members disappear from the
/// base surface again, `dart test` cannot load this file.
Object lockstepKeyOf<T extends ZorphyEntityBase>(
  ZorphyEntityDescriptor<T> descriptor,
  T entity,
) => descriptor.principalKeyOf(entity);

Field<T, Object?> lockstepKeyField<T extends ZorphyEntityBase>(
  ZorphyEntityDescriptor<T> descriptor,
) => descriptor.principalKeyField;

final class _Entity
    implements ZorphyEntityBase<Object>, ZorphyBoundedWireEncodable {
  const _Entity(this.id, this.sku);

  final String id;
  final String sku;

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'id': id,
    'sku': sku,
  };
}

Field<_Entity, Object?> _field(String name, Object? Function(_Entity) read) =>
    Field<_Entity, Object?>(name, read);

final class _SingleDescriptor implements ZorphySingleKeyDescriptor<_Entity> {
  @override
  List<ZorphyIndex<_Entity>> get indexes => const <ZorphyIndex<_Entity>>[];

  final Field<_Entity, Object?> _id = _field('id', (entity) => entity.id);

  @override
  String get typeName => '_Entity';

  @override
  int get schemaVersion => 1;

  @override
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  get migrateWire => null;

  @override
  List<Field<_Entity, Object?>> get principalKeyFields => [_id];

  @override
  List<Field<_Entity, Object?>> get fields => [
    _id,
    _field('sku', (entity) => entity.sku),
  ];

  @override
  Field<_Entity, Object?> get principalKeyField => _id;

  @override
  Object principalKeyOf(_Entity entity) => entity.id;

  @override
  Map<String, Object?> encodeKey(_Entity entity) => {'id': entity.id};

  @override
  ZorphyBoundaryResult<Object?> decodeKey(Map<String, Object?> key) =>
      key['id'] is String
      ? BoundaryOk<Object?>(key['id'])
      : const BoundaryErr<Object?>(
          targetType: '_Entity',
          violations: [
            FieldViolation(path: '/id', expected: 'String', actual: 'null'),
          ],
        );

  @override
  ZorphyBoundaryResult<void> validateKey(_Entity entity) =>
      const BoundaryOk<void>(null);

  @override
  String keyDigest(_Entity entity) => 'id:${entity.id}';

  @override
  Object? keyComponent(_Entity entity, String field) =>
      field == 'id' ? entity.id : null;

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
}

final class _CompositeDescriptor implements ZorphyEntityDescriptor<_Entity> {
  @override
  List<ZorphyIndex<_Entity>> get indexes => const <ZorphyIndex<_Entity>>[];

  final Field<_Entity, Object?> _id = _field('id', (entity) => entity.id);
  final Field<_Entity, Object?> _sku = _field('sku', (entity) => entity.sku);

  @override
  String get typeName => '_Entity';

  @override
  int get schemaVersion => 1;

  @override
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  get migrateWire => null;

  @override
  List<Field<_Entity, Object?>> get principalKeyFields => [_id, _sku];

  @override
  List<Field<_Entity, Object?>> get fields => [_id, _sku];

  @override
  Map<String, Object?> encodeKey(_Entity entity) => {
    'id': entity.id,
    'sku': entity.sku,
  };

  @override
  ZorphyBoundaryResult<Object?> decodeKey(Map<String, Object?> key) =>
      BoundaryOk<Object?>(key);

  @override
  ZorphyBoundaryResult<void> validateKey(_Entity entity) =>
      const BoundaryOk<void>(null);

  @override
  String keyDigest(_Entity entity) => 'id:${entity.id}|sku:${entity.sku}';

  @override
  Object? keyComponent(_Entity entity, String field) => switch (field) {
    'id' => entity.id,
    'sku' => entity.sku,
    _ => null,
  };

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
}

/// A descriptor whose identity list is supplied directly, so one fixture
/// covers the empty-identity and null-value failure modes the shim names
/// (issue #962).
final class _RawDescriptor implements ZorphyEntityDescriptor<_Entity> {
  @override
  List<ZorphyIndex<_Entity>> get indexes => const <ZorphyIndex<_Entity>>[];

  _RawDescriptor(this._keyFields);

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
}

void main() {
  const entity = _Entity('a-1', 's-9');

  group('base descriptor scalar accessors (issue #955)', () {
    test('a single-key descriptor answers through the base type', () {
      final ZorphyEntityDescriptor<_Entity> descriptor = _SingleDescriptor();

      expect(lockstepKeyOf(descriptor, entity), 'a-1');
      expect(lockstepKeyField(descriptor).name, 'id');
      expect(
        descriptor.principalKeyField,
        same(descriptor.principalKeyFields.single),
      );
    });

    test('a composite descriptor names the identity it cannot reduce', () {
      final ZorphyEntityDescriptor<_Entity> descriptor = _CompositeDescriptor();

      expect(
        () => descriptor.principalKeyField,
        throwsA(
          isA<UnsupportedError>()
              .having(
                (error) => error.message,
                'message',
                contains('composite'),
              )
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
  });

  group('shim failure modes (issue #962)', () {
    test('an empty identity is named as empty, never composite', () {
      final ZorphyEntityDescriptor<_Entity> descriptor = _RawDescriptor(
        const [],
      );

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
      expect(
        () => descriptor.principalKeyOf(entity),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('a null identity value is refused by name, not a TypeError', () {
      final ZorphyEntityDescriptor<_Entity> descriptor = _RawDescriptor([
        Field<_Entity, Object?>('id', (entity) => null),
      ]);

      expect(
        () => descriptor.principalKeyOf(entity),
        throwsA(
          isA<UnsupportedError>()
              .having((error) => error.message, 'message', contains('id'))
              .having((error) => error.message, 'message', contains('null'))
              // Same gap as the no-extractor hint (#991): this message was
              // compared by its subject only, so the sweep could rewrite the
              // `validateKey / encodeKey` separator and every test still passed.
              .having(
                (error) => error.message,
                'message',
                contains(
                  'use validateKey / encodeKey instead of principalKeyOf',
                ),
              ),
        ),
      );
    });

    test('an identity field without a value extractor is refused by name', () {
      final ZorphyEntityDescriptor<_Entity> descriptor = _RawDescriptor([
        const Field<_Entity, Object?>('id'),
      ]);

      expect(
        () => descriptor.principalKeyOf(entity),
        throwsA(
          isA<UnsupportedError>()
              .having(
                (error) => error.message,
                'message',
                contains('extractor'),
              )
              // The remedy, pinned as the whole sentence: the sweep mutated the
              // `/` in `encodeKey / keyDigest` to `*` and nothing noticed,
              // because this hint's text was compared only by its subject.
              .having(
                (error) => error.message,
                'message',
                contains('use encodeKey / keyDigest instead of principalKeyOf'),
              ),
        ),
      );
    });
  });
}
