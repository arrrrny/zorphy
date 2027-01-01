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

ZorphyDescriptorField<_Entity, Object?> _field(
  String name,
  Object? Function(_Entity) read,
) => ZorphyDescriptorField<_Entity, Object?>(name, read);

base class _SingleDescriptor implements ZorphySingleKeyDescriptor<_Entity> {
  @override
  List<ZorphyIndex<_Entity>> get indexes => const <ZorphyIndex<_Entity>>[];

  final ZorphyDescriptorField<_Entity, Object?> _id = _field(
    'id',
    (entity) => entity.id,
  );

  @override
  String get typeName => '_Entity';

  @override
  int get schemaVersion => 1;

  @override
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  get migrateWire => null;

  @override
  List<ZorphyDescriptorField<_Entity, Object?>> get principalKeyFields => [_id];

  @override
  List<ZorphyDescriptorField<_Entity, Object?>> get fields => [
    _id,
    _field('sku', (entity) => entity.sku),
  ];

  @override
  ZorphyDescriptorField<_Entity, Object?> get principalKeyField => _id;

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
  ZorphyDescriptorField<_Entity, Object?>? fieldByPath(String jsonPointer) =>
      null;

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

base class _CompositeDescriptor implements ZorphyEntityDescriptor<_Entity> {
  @override
  List<ZorphyIndex<_Entity>> get indexes => const <ZorphyIndex<_Entity>>[];

  final ZorphyDescriptorField<_Entity, Object?> _id = _field(
    'id',
    (entity) => entity.id,
  );
  final ZorphyDescriptorField<_Entity, Object?> _sku = _field(
    'sku',
    (entity) => entity.sku,
  );

  @override
  String get typeName => '_Entity';

  @override
  int get schemaVersion => 1;

  @override
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  get migrateWire => null;

  @override
  List<ZorphyDescriptorField<_Entity, Object?>> get principalKeyFields => [
    _id,
    _sku,
  ];

  @override
  List<ZorphyDescriptorField<_Entity, Object?>> get fields => [_id, _sku];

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
  ZorphyDescriptorField<_Entity, Object?>? fieldByPath(String jsonPointer) =>
      null;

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

  group('descriptor capability extensions (issue #1274)', () {
    test(
      'patchFromWire dispatches to a capable descriptor through the base type',
      () {
        final capable = _CapableCompositeDescriptor();
        final ZorphyEntityDescriptor<_Entity> descriptor = capable;

        final result = descriptor.patchFromWire({'id': 'a-1'});
        expect(result.getOrThrow().toWire(), {'id': 'a-1'});
        // The raw map is forwarded, not re-read or dropped.
        expect(capable.lastRaw, {'id': 'a-1'});

        expect(descriptor.patchFromWire(const {}).isOk, isFalse);
      },
    );

    test('keyDigestFromMap dispatches to a capable descriptor through the base type', () {
      final ZorphyEntityDescriptor<_Entity> descriptor =
          _CapableCompositeDescriptor();

      expect(
        descriptor.keyDigestFromMap({'id': 'a-1', 'sku': 's-9'}).getOrThrow(),
        'id:a-1|sku:s-9',
      );

      // A component the digest cannot read is a boundary error, not a throw.
      expect(descriptor.keyDigestFromMap({'sku': 's-9'}).isOk, isFalse);
    });

    test('keyDigestOf dispatches on the single-key family', () {
      final capable = _CapableSingleDescriptor();
      final ZorphySingleKeyDescriptor<_Entity> descriptor = capable;

      expect(descriptor.keyDigestOf('a-1'), 'id:a-1');
      // The key value is forwarded, not re-derived from a field read.
      expect(capable.lastKey, 'a-1');
    });

    test('keyDigestOf dispatches on the composite-key family', () {
      final ZorphyCompositeKeyDescriptor<_Entity, Object?> descriptor =
          _CapableCompositeDescriptor();

      expect(
        descriptor.keyDigestOf(const {'id': 'a-1'}),
        'composite:{id: a-1}',
      );
    });

    test(
      'a legacy descriptor without the capability throws UnsupportedError',
      () {
        final ZorphyEntityDescriptor<_Entity> legacy = _CompositeDescriptor();
        expect(() => legacy.patchFromWire(const {}), throwsUnsupportedError);
        expect(() => legacy.keyDigestFromMap(const {}), throwsUnsupportedError);

        final ZorphySingleKeyDescriptor<_Entity> legacySingle =
            _SingleDescriptor();
        expect(() => legacySingle.keyDigestOf('a-1'), throwsUnsupportedError);
      },
    );

    test('the error names the missing member and the regeneration path', () {
      final ZorphyEntityDescriptor<_Entity> legacy = _CompositeDescriptor();

      expect(
        () => legacy.patchFromWire(const {}),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            allOf(contains('patchFromWire'), contains('.zorphy.dart')),
          ),
        ),
      );
    });

    group('common wire-descriptor contract (issue #1462)', () {
      test('a type descriptor satisfies the shared wire contract', () {
        final ZorphyWireDescriptor<_Value> asWire = _ValueDescriptor();
        expect(asWire.fromWire(const {'label': 'y'}).getOrThrow().label, 'y');
      });

      test('state and union descriptors satisfy the shared wire contract', () {
        final ZorphyWireDescriptor<_FakeState> stateWire =
            _FakeStateDescriptor();
        final ZorphyWireDescriptor<_FakeUnion> unionWire =
            _FakeUnionDescriptor();

        expect(stateWire.fromWire(const {}).getOrThrow(), isA<_FakeState>());
        expect(unionWire.fromWire(const {}).getOrThrow(), isA<_FakeUnion>());
        expect(stateWire, isA<ZorphyWireDescriptor<_FakeState>>());
        expect(unionWire, isA<ZorphyWireDescriptor<_FakeUnion>>());
      });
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
  List<ZorphyDescriptorField<_Value, Object?>> get fields => [
    ZorphyDescriptorField<_Value, Object?>('label', (value) => value.label),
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
  ZorphyDescriptorField<_Value, Object?>? fieldByPath(String jsonPointer) {
    final name = jsonPointer.startsWith('/')
        ? jsonPointer.substring(1)
        : jsonPointer;
    for (final field in fields) {
      if (field.name == name) return field;
    }
    return null;
  }
}

/// The minimal patch the capability results carry: only the wire surface the
/// dispatch tests read.
final class _FakePatch implements ZorphyPatch<_Entity> {
  const _FakePatch(this.wire);

  final Map<String, Object?> wire;

  @override
  bool get isEmpty => wire.isEmpty;

  @override
  bool get isNotEmpty => wire.isNotEmpty;

  @override
  _Entity apply(_Entity target) => target;

  @override
  ZorphyPatch<_Entity> compose(covariant ZorphyPatch<_Entity> next) => next;

  @override
  ZorphyPatch<_Entity> invert(_Entity before) => this;

  @override
  Map<String, Object?> toWire() => wire;

  @override
  Set<String> get changedPaths => wire.keys.map((key) => '/$key').toSet();
}

/// A single-key descriptor generated by a CURRENT emitter: it declares the
/// digest-of-key capability on top of the scalar surface, and records the
/// key it was handed so the tests can pin the forwarding.
final class _CapableSingleDescriptor extends _SingleDescriptor
    implements ZorphySingleKeyDigestible<_Entity> {
  Object? lastKey;

  @override
  String keyDigestOf(Object key) {
    lastKey = key;
    return 'id:$key';
  }
}

/// An entity descriptor generated by a CURRENT emitter: it declares the
/// patch-wire and key-map capabilities on top of the composite surface, and
/// records the wire mode it was handed so the tests can pin the forwarding.
final class _CapableCompositeDescriptor extends _CompositeDescriptor
    implements
        ZorphyPatchWireDecodable<_Entity>,
        ZorphyKeyMapDigestible<_Entity>,
        ZorphyCompositeKeyDigestible<_Entity, Object?> {
  Map<String, Object?>? lastRaw;

  @override
  ZorphyBoundaryResult<ZorphyPatch<_Entity>> patchFromWire(
    Map<String, Object?> raw,
  ) {
    lastRaw = raw;
    return raw['id'] is String
        ? BoundaryOk<ZorphyPatch<_Entity>>(_FakePatch(raw))
        : BoundaryErr<ZorphyPatch<_Entity>>(
            targetType: '_Entity',
            violations: [
              const FieldViolation(
                path: '/id',
                expected: 'String',
                actual: 'null',
              ),
            ],
          );
  }

  @override
  ZorphyBoundaryResult<String> keyDigestFromMap(Map<String, Object?> key) =>
      key['id'] is String
      ? BoundaryOk<String>('id:${key['id']}|sku:${key['sku']}')
      : const BoundaryErr<String>(
          targetType: '_Entity',
          violations: [
            FieldViolation(path: '/id', expected: 'String', actual: 'null'),
          ],
        );

  @override
  String keyDigestOf(Object? key) => 'composite:$key';
}

// AC4 (issue #1462): the descriptor strategy for the state and union
// archetypes — both conform to the common wire-descriptor contract, exactly
// like the value and intent families.
final class _FakeState implements ZorphyStateBase {
  const _FakeState();
}

final class _FakeUnion implements ZorphyUnionBase {
  const _FakeUnion();
}

final class _FakeStateDescriptor implements ZorphyStateDescriptor<_FakeState> {
  const _FakeStateDescriptor();

  @override
  ZorphyBoundaryResult<_FakeState> fromWire(Map<String, Object?> raw) =>
      const BoundaryOk<_FakeState>(_FakeState());
}

final class _FakeUnionDescriptor implements ZorphyUnionDescriptor<_FakeUnion> {
  const _FakeUnionDescriptor();

  @override
  ZorphyBoundaryResult<_FakeUnion> fromWire(Map<String, Object?> raw) =>
      const BoundaryOk<_FakeUnion>(_FakeUnion());
}
