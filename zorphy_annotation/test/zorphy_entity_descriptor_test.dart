import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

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

void main() {
  const entity = _Entity('a-1', 's-9');

  group('descriptor identity surface', () {
    test('a single-key descriptor answers its scalar accessors', () {
      final ZorphySingleKeyDescriptor<_Entity> descriptor = _SingleDescriptor();

      expect(descriptor.principalKeyField.name, 'id');
      expect(descriptor.principalKeyOf(entity), 'a-1');
      expect(
        descriptor.principalKeyField,
        same(descriptor.principalKeyFields.single),
      );
    });

    test('the base type carries the composite-safe identity API', () {
      final ZorphyEntityDescriptor<_Entity> descriptor = _CompositeDescriptor();

      expect(descriptor.encodeKey(entity), {'id': 'a-1', 'sku': 's-9'});
      expect(descriptor.keyDigest(entity), 'id:a-1|sku:s-9');
      expect(descriptor.keyComponent(entity, 'sku'), 's-9');
      expect(descriptor.validateKey(entity), isA<BoundaryOk<void>>());
    });
  });

  group('shared type descriptor surface (zorphy#1167)', () {
    test('an entity descriptor is a type descriptor', () {
      final ZorphyTypeDescriptor<_Entity> descriptor = _SingleDescriptor();

      expect(descriptor.typeName, '_Entity');
      expect(descriptor.fields.map((field) => field.name), contains('sku'));
    });

    test('a value descriptor carries fields and the wire codec only', () {
      final ZorphyValueDescriptor<_Value> valueDescriptor = _ValueDescriptor();
      final ZorphyTypeDescriptor<_Value> descriptor = valueDescriptor;

      expect(descriptor.typeName, '_Value');
      expect(descriptor.fields.map((field) => field.name), ['label']);
      expect(descriptor.toWire(const _Value('x')), {'label': 'x'});
      expect(descriptor.fromWire({'label': 'y'}).getOrThrow().label, 'y');
      expect(descriptor.fieldByPath('label')?.name, 'label');
      expect(descriptor.fieldByPath('/missing'), isNull);
      // The identity surface is a DIFFERENT family interface: a value has no
      // principal key, so it must not be usable where an entity is expected.
      expect(valueDescriptor, isNot(isA<ZorphyEntityDescriptor>()));
    });
  });
}

final class _Value implements ZorphyValueBase, ZorphyBoundedWireEncodable {
  const _Value(this.label);

  final String label;

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'label': label,
  };
}

final class _ValueDescriptor implements ZorphyValueDescriptor<_Value> {
  @override
  String get typeName => '_Value';

  @override
  List<Field<_Value, Object?>> get fields => [
    Field<_Value, Object?>('label', (value) => value.label),
  ];

  @override
  Map<String, Object?> toWire(_Value entity) => entity.toWire();

  @override
  ZorphyBoundaryResult<_Value> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) => raw['label'] is String
      ? BoundaryOk<_Value>(_Value(raw['label']! as String))
      : const BoundaryErr<_Value>(
          targetType: '_Value',
          violations: [
            FieldViolation(path: '/label', expected: 'String', actual: 'null'),
          ],
        );

  @override
  Field<_Value, Object?>? fieldByPath(String jsonPointer) {
    final name = jsonPointer.startsWith('/')
        ? jsonPointer.substring(1)
        : jsonPointer;
    for (final field in fields) {
      if (field.name == name) return field;
    }
    return null;
  }
}
