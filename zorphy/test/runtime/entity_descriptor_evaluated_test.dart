import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  test('entity descriptor preserves its generic runtime contract', () {
    const previous = _Entity(id: 'a', value: 1);
    const next = _Entity(id: 'a', value: 2);
    final id = ZorphyDescriptorField<_Entity, Object?>(
      'id',
      (entity) => entity.id,
    );
    final value = ZorphyDescriptorField<_Entity, Object?>(
      'value',
      (entity) => entity.value,
    );
    final ZorphyEntityDescriptor<_Entity> descriptor = _Descriptor(id, value);

    final patch = descriptor.diff(previous, next);
    expect((patch as _Patch).next, same(next));

    final applied = descriptor.applyPatch(previous, patch);
    expect(applied, same(next));
    expect(descriptor.encodeKey(applied), <String, Object?>{'id': 'a'});
    expect(descriptor.typeName, '_Entity');
    expect(descriptor.schemaVersion, 2);
    expect(descriptor.migrateWire, isNotNull);
    expect(descriptor.principalKeyFields, [same(id)]);
    expect(descriptor.fields, [id, value]);
    expect(descriptor.fieldByPath('/id'), same(id));
    expect(descriptor.fieldByPath('value'), same(value));
    expect(descriptor.fieldByPath('/missing'), isNull);
    expect(descriptor.toWire(applied), {'id': 'a', 'value': 2});

    final decoded = descriptor.fromWire({'id': 'b', 'value': 3}).getOrThrow();
    expect(decoded, const _Entity(id: 'b', value: 3));

    final v1Payload = <String, Object?>{'id': 'c', 'oldValue': 7};
    final upgraded = descriptor.migrateWire!(v1Payload, 1);
    expect(upgraded, {'id': 'c', 'value': 7});
    final upgradedDecoded = descriptor.fromWire(v1Payload).getOrThrow();
    expect(upgradedDecoded, const _Entity(id: 'c', value: 7));

    // The seam forwards the wire mode: the transport default stays tolerant of
    // additive keys, while a persistence caller asks for strict and gets the
    // unknown key rejected (arrrrny/zorphy#892).
    final withUnknown = <String, Object?>{'id': 'b', 'value': 3, 'extra': 1};
    expect(
      descriptor.fromWire(withUnknown).isOk,
      isTrue,
      reason: 'tolerant is the default transport policy',
    );
    expect(
      descriptor.fromWire(withUnknown, mode: ZorphyWireMode.strict).isOk,
      isFalse,
      reason: 'strict rejects a key the entity does not declare',
    );
    // migrateWire runs BEFORE the strict key check: the v1 payload's legacy
    // 'oldValue' key is renamed by the upcaster, so strict does not reject it.
    expect(
      descriptor.fromWire(v1Payload, mode: ZorphyWireMode.strict).getOrThrow(),
      const _Entity(id: 'c', value: 7),
    );

    final base = _Patch(next, key: 'shared');
    final overlapping = _Patch(next, key: 'shared');
    final disjoint = _Patch(next, key: 'other');
    expect(descriptor.conflictingPaths(base, overlapping), {'/shared'});
    expect(descriptor.conflictingPaths(base, disjoint), isEmpty);

    final composed = descriptor.composePatches(base, overlapping);
    expect(composed, same(overlapping));
  });
}

final class _Entity
    implements ZorphyEntityBase<String>, ZorphyBoundedWireEncodable {
  final String id;
  final int value;

  const _Entity({required this.id, required this.value});

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'id': id,
    'value': value,
  };

  @override
  bool operator ==(Object other) =>
      other is _Entity && other.id == id && other.value == value;

  @override
  int get hashCode => Object.hash(id, value);
}

final class _Descriptor implements ZorphySingleKeyDescriptor<_Entity> {
  @override
  List<ZorphyIndex<_Entity>> get indexes => const <ZorphyIndex<_Entity>>[];

  final ZorphyDescriptorField<_Entity, Object?> _id;
  final ZorphyDescriptorField<_Entity, Object?> _value;

  _Descriptor(this._id, this._value);

  @override
  String get typeName => '_Entity';

  @override
  int get schemaVersion => 2;

  @override
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  get migrateWire =>
      (raw, fromVersion) =>
          {...raw, 'value': raw['oldValue'] ?? raw['value']}
            ..remove('oldValue');

  @override
  ZorphyBoundaryResult<_Entity> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    final fromVersion = raw['schemaVersion'] is int
        ? raw['schemaVersion'] as int
        : 1;
    var migrated = raw;
    if (fromVersion < schemaVersion) {
      migrated = migrateWire!(Map<String, Object?>.of(raw), fromVersion);
    }
    if (mode == ZorphyWireMode.strict) {
      final unknown = migrated.keys
          .where((key) => key != 'id' && key != 'value')
          .toList();
      if (unknown.isNotEmpty) {
        return BoundaryErr<_Entity>(
          targetType: '_Entity',
          violations: [
            for (final key in unknown)
              FieldViolation(
                path: '/$key',
                expected: 'a declared field',
                actual: 'unknown key',
                code: 'unknown_field',
              ),
          ],
        );
      }
    }
    return BoundaryOk(
      _Entity(id: migrated['id']! as String, value: migrated['value']! as int),
    );
  }

  @override
  ZorphyDescriptorField<_Entity, Object?> get principalKeyField => _id;

  @override
  List<ZorphyDescriptorField<_Entity, Object?>> get principalKeyFields => [_id];

  @override
  Map<String, Object?> encodeKey(_Entity entity) => {'id': entity.id};

  @override
  ZorphyBoundaryResult<Object?> decodeKey(Map<String, Object?> key) =>
      BoundaryOk<Object?>(key['id']);

  @override
  ZorphyBoundaryResult<void> validateKey(_Entity entity) =>
      const BoundaryOk<void>(null);

  @override
  String keyDigest(_Entity entity) => '${entity.id.length}:${entity.id}|';

  @override
  Object? keyComponent(_Entity entity, String field) =>
      field == 'id' ? entity.id : null;

  @override
  List<ZorphyDescriptorField<_Entity, Object?>> get fields => [_id, _value];

  @override
  ZorphyPatch<_Entity> diff(_Entity previous, _Entity next) => _Patch(next);

  @override
  _Entity applyPatch(_Entity entity, ZorphyPatch<_Entity> patch) =>
      patch.apply(entity);

  @override
  Map<String, Object?> toWire(_Entity entity) => {
    'id': entity.id,
    'value': entity.value,
  };

  @override
  Object principalKeyOf(_Entity entity) => entity.id;

  @override
  ZorphyDescriptorField<_Entity, Object?>? fieldByPath(String jsonPointer) {
    final name = jsonPointer.startsWith('/')
        ? jsonPointer.substring(1)
        : jsonPointer;
    return switch (name) {
      'id' => _id,
      'value' => _value,
      _ => null,
    };
  }

  @override
  Set<String> conflictingPaths(
    ZorphyPatch<_Entity> a,
    ZorphyPatch<_Entity> b,
  ) => a.changedPaths.intersection(b.changedPaths);

  @override
  ZorphyPatch<_Entity> composePatches(
    ZorphyPatch<_Entity> base,
    ZorphyPatch<_Entity> next,
  ) => base.compose(next);
}

final class _Patch implements ZorphyPatch<_Entity> {
  final _Entity? next;
  final String key;

  const _Patch(this.next, {this.key = 'value'});

  @override
  bool get isEmpty => next == null;

  @override
  bool get isNotEmpty => !isEmpty;

  @override
  _Entity apply(_Entity target) => next ?? target;

  @override
  ZorphyPatch<_Entity> compose(covariant ZorphyPatch<_Entity> next) => next;

  @override
  ZorphyPatch<_Entity> invert(_Entity before) => _Patch(before);

  @override
  Map<String, Object?> toWire() => next == null ? {} : {key: next!.value};

  @override
  Set<String> get changedPaths =>
      next == null ? const <String>{} : <String>{'/$key'};
}
