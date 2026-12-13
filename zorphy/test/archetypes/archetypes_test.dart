import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ZorphyEntity', () {
    test(
      'defaults: no principalKey, kind discriminator, no explicit subtypes',
      () {
        const e = ZorphyEntity();
        expect(e.principalKey, isNull);
        expect(e.discriminator, 'kind');
        expect(e.explicitSubTypes, isEmpty);
      },
    );

    test('carries an explicit principalKey and overrides', () {
      const e = ZorphyEntity(
        principalKey: #id,
        discriminator: 'type',
        explicitSubTypes: [ZorphyEntity, ZorphyEntity],
      );
      expect(e.principalKey, #id);
      expect(e.discriminator, 'type');
      expect(e.explicitSubTypes, hasLength(2));
    });

    test('is const-constructible', () {
      const a = ZorphyEntity(principalKey: #uuid);
      const b = ZorphyEntity(principalKey: #uuid);
      expect(identical(a, b), isTrue);
    });
  });

  group('ZorphyState', () {
    test('defaults', () {
      const s = ZorphyState();
      expect(s.discriminator, 'kind');
      expect(s.explicitSubTypes, isEmpty);
    });

    test('overrides', () {
      const s = ZorphyState(
        discriminator: 'state',
        explicitSubTypes: [ZorphyState],
      );
      expect(s.discriminator, 'state');
      expect(s.explicitSubTypes, [ZorphyState]);
    });
  });

  group('ZorphyUnion', () {
    test('default discriminator', () {
      const u = ZorphyUnion();
      expect(u.discriminator, 'kind');
    });

    test('override discriminator', () {
      const u = ZorphyUnion(discriminator: 'variant');
      expect(u.discriminator, 'variant');
    });
  });

  group('ZorphyIntent', () {
    test('replaySafe is representable in both states', () {
      const safe = ZorphyIntent(replaySafe: true);
      const unsafe = ZorphyIntent(replaySafe: false);
      expect(safe.replaySafe, isTrue);
      expect(unsafe.replaySafe, isFalse);
      expect(safe.discriminator, 'kind');
      expect(safe.explicitSubTypes, isEmpty);
    });

    test('override discriminator and subtypes', () {
      const i = ZorphyIntent(
        replaySafe: true,
        discriminator: 'command',
        explicitSubTypes: [ZorphyIntent],
      );
      expect(i.discriminator, 'command');
      expect(i.explicitSubTypes, [ZorphyIntent]);
    });
  });

  group('ZorphyValue', () {
    test('defaults', () {
      const v = ZorphyValue();
      expect(v.discriminator, 'kind');
      expect(v.explicitSubTypes, isEmpty);
    });

    test('overrides', () {
      const v = ZorphyValue(
        discriminator: 'v',
        explicitSubTypes: [ZorphyValue],
      );
      expect(v.discriminator, 'v');
      expect(v.explicitSubTypes, [ZorphyValue]);
    });
  });

  group('ZorphyMock', () {
    test('empty seed', () {
      const m = ZorphyMock();
      expect(m.preset, isNull);
      expect(m.example, isNull);
    });

    test('named preset', () {
      const m = ZorphyMock(preset: ZorphyMockPresets.email);
      expect(m.preset, 'email');
    });

    test('literal example', () {
      const m = ZorphyMock(example: 'seed-42');
      expect(m.example, 'seed-42');
    });

    test('every reserved preset is a distinct documented name', () {
      expect(ZorphyMockPresets.all, ['email', 'uuid', 'price', 'url']);
      expect(ZorphyMockPresets.all.toSet(), hasLength(4));
    });
  });

  group('archetype base markers', () {
    test(
      'a subtype can implement its archetype base and the common marker',
      () {
        final e = _FakeEntity();
        final ZorphyEntityBase<Object> asEntity = e;
        final ZorphyPolymorphicBase asPoly = e;
        expect(asEntity, same(e));
        expect(asPoly, same(e));

        final ZorphyStateBase s = _FakeState();
        final ZorphyUnionBase u = _FakeUnion();
        final ZorphyIntentBase i = _FakeIntent();
        final ZorphyValueBase v = _FakeValue();
        expect(s, isA<ZorphyStateBase>());
        expect(u, isA<ZorphyPolymorphicBase>());
        expect(i, isA<ZorphyPolymorphicBase>());
        expect(v, isA<ZorphyPolymorphicBase>());
        // The common marker carries the wire surface, so any archetype is
        // encodable through its base without a `dynamic` cast.
        expect(asPoly.toWire(), {'id': 1});
        expect(v.toWire(), {'value': 1});
        // An intent's identity is callable through its base, no `dynamic`.
        expect(i.intentDigest(), 'digest');
      },
    );
  });
}

// Test doubles use the _Fake prefix to name their role.
class _FakeEntity
    implements ZorphyBoundedWireEncodable, ZorphyEntityBase<Object> {
  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {'id': 1};
}

class _FakeState implements ZorphyBoundedWireEncodable, ZorphyStateBase {
  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'state': 1,
  };
}

class _FakeUnion implements ZorphyBoundedWireEncodable, ZorphyUnionBase {
  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'union': 1,
  };
}

class _FakeIntent
    implements
        ZorphyBoundedWireEncodable,
        ZorphyIntentBase,
        ZorphyIntentDigestible {
  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'intent': 1,
  };

  @override
  String intentDigest() => 'digest';
}

class _FakeValue implements ZorphyBoundedWireEncodable, ZorphyValueBase {
  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'value': 1,
  };
}
