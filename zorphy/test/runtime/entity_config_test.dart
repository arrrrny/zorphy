import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

void main() {
  group('UnionVariantDefinition.className', () {
    test('pascal-cases a snake name', () {
      const v = UnionVariantDefinition(name: 'admin_user');
      expect(v.className, 'AdminUser');
    });

    test('strips leading dollars', () {
      const v = UnionVariantDefinition(name: r'$$Admin');
      expect(v.className, 'Admin');
    });

    test('handles empty parts from repeated separators', () {
      const v = UnionVariantDefinition(name: 'a__b');
      expect(v.className, 'AB');
    });

    test('splits on hyphens', () {
      const v = UnionVariantDefinition(name: 'admin-user');
      expect(v.className, 'AdminUser');
    });
  });

  group('EntityConfig effectiveArchetype', () {
    test('explicit archetype wins', () {
      const c = EntityConfig(
        name: 'X',
        archetype: ZorphyArchetype.state,
        isSealed: true,
      );
      expect(c.effectiveArchetype, ZorphyArchetype.state);
    });

    test('sealed implies union', () {
      const c = EntityConfig(name: 'X', isSealed: true);
      expect(c.effectiveArchetype, ZorphyArchetype.union);
    });

    test('entity kind yields entity', () {
      const c = EntityConfig(name: 'X', kind: ZorphyKind.entity);
      expect(c.effectiveArchetype, ZorphyArchetype.entity);
    });

    test('non-entity kind yields value', () {
      const c = EntityConfig(name: 'X', kind: ZorphyKind.valueObject);
      expect(c.effectiveArchetype, ZorphyArchetype.value);
    });
  });

  group('EntityConfig className / snakeName', () {
    test('className pascal-cases and strips dollars', () {
      const c = EntityConfig(name: r'$user_profile');
      expect(c.className, 'UserProfile');
    });

    test('className splits on hyphens', () {
      const c = EntityConfig(name: 'user-profile');
      expect(c.className, 'UserProfile');
    });

    test('snakeName reverses className', () {
      const c = EntityConfig(name: 'UserProfile');
      expect(c.snakeName, 'user_profile');
    });

    test('defaultOutputDir is the entities path', () {
      const c = EntityConfig(name: 'X');
      expect(c.defaultOutputDir, 'lib/src/domain/entities');
    });
  });

  group('EnumConfig className / snakeName', () {
    test('className pascal-cases', () {
      const e = EnumConfig(name: 'user_role');
      expect(e.className, 'UserRole');
    });

    test('className splits on hyphens', () {
      const e = EnumConfig(name: 'user-role');
      expect(e.className, 'UserRole');
    });

    test('snakeName reverses className', () {
      const e = EnumConfig(name: 'UserRole');
      expect(e.snakeName, 'user_role');
    });

    test('defaultOutputDir is the entities path', () {
      const e = EnumConfig(name: 'X');
      expect(e.defaultOutputDir, 'lib/src/domain/entities');
    });
  });

  group('EntityResult.isSuccess', () {
    test('success requires no error and created', () {
      const ok = EntityResult(className: 'X', filePath: '/x', content: '');
      expect(ok.isSuccess, isTrue);
    });

    test('error makes it a failure', () {
      const err = EntityResult(
        className: 'X',
        filePath: '/x',
        content: '',
        error: 'boom',
      );
      expect(err.isSuccess, isFalse);
    });

    test('not-created makes it a failure', () {
      const nc = EntityResult(
        className: 'X',
        filePath: '/x',
        content: '',
        created: false,
      );
      expect(nc.isSuccess, isFalse);
    });
  });

  group('EnumResult.isSuccess', () {
    test('success requires no error and created', () {
      const ok = EnumResult(enumName: 'X', filePath: '/x', content: '');
      expect(ok.isSuccess, isTrue);
    });

    test('error makes it a failure', () {
      const err = EnumResult(
        enumName: 'X',
        filePath: '/x',
        content: '',
        error: 'boom',
      );
      expect(err.isSuccess, isFalse);
    });

    test('not-created makes it a failure', () {
      const nc = EnumResult(
        enumName: 'X',
        filePath: '/x',
        content: '',
        created: false,
      );
      expect(nc.isSuccess, isFalse);
    });
  });

  group('FieldDefinition.parse external edge cases', () {
    test('bare ! throws', () {
      expect(() => FieldDefinition.parse('url:!'), throwsArgumentError);
    });
  });
}
