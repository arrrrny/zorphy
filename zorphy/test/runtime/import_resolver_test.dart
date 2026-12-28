import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';
import 'package:zorphy/src/cli/services/import_resolver.dart';

void main() {
  late Directory tmp;
  late ImportResolver resolver;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_ir_');
    resolver = ImportResolver(baseOutputDir: tmp.path);
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Directory entity(String name) {
    final d = Directory(p.join(tmp.path, name));
    d.createSync(recursive: true);
    return d;
  }

  group('resolveImports', () {
    test('primitive field yields no imports', () {
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'id', type: 'String'),
        const FieldDefinition(name: 'age', type: 'int'),
      ]);
      expect(imports, isEmpty);
    });

    test('non-external sibling entity on disk is imported', () {
      entity('country');
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'country', type: 'Country'),
      ]);
      expect(imports, contains("import '../country/country.dart';"));
    });

    test('non-external unknown type triggers the enums import', () {
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'role', type: 'Role'),
      ]);
      expect(imports, contains("import '../enums/index.dart';"));
    });

    test('external type with a sibling on disk is imported', () {
      entity('web_uri');
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'uri', type: 'WebUri', isExternal: true),
      ]);
      expect(imports, contains("import '../web_uri/web_uri.dart';"));
    });

    test('external type without a sibling is left to the user', () {
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'uri', type: 'WebUri', isExternal: true),
      ]);
      expect(imports, isEmpty);
    });

    test('\$-prefixed type resolves as a sibling', () {
      // Genuine local sibling on disk — the resolver must keep the relative
      // import for it (issue #1421 did not change sibling resolution).
      entity('country');
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'country', type: r'$Country'),
      ]);
      expect(imports, contains("import '../country/country.dart';"));
    });

    test('\$\$-prefixed self-reference strips all dollars and is skipped', () {
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'self', type: r'$$User'),
      ]);
      expect(imports, isEmpty);
    });

    test('self-reference is skipped', () {
      final imports = resolver.resolveImports('User', [
        const FieldDefinition(name: 'self', type: 'User'),
      ]);
      expect(imports, isEmpty);
    });

    test('extendsInterface is imported', () {
      entity('base');
      final imports = resolver.resolveImports(
        'User',
        [],
        extendsInterface: 'Base',
      );
      expect(imports, contains("import '../base/base.dart';"));
    });

    test('\$\$-prefixed extendsInterface equal to className is skipped', () {
      final imports = resolver.resolveImports(
        'User',
        [],
        extendsInterface: r'$$User',
      );
      expect(imports, isEmpty);
    });

    test('extendsInterface equal to className is skipped', () {
      final imports = resolver.resolveImports(
        'User',
        [],
        extendsInterface: 'User',
      );
      expect(imports, isEmpty);
    });

    test('explicitSubtypes are imported', () {
      entity('admin');
      final imports = resolver.resolveImports(
        'User',
        [],
        explicitSubtypes: ['Admin'],
      );
      expect(imports, contains("import '../admin/admin.dart';"));
    });

    test('explicitSubtype equal to className is skipped', () {
      final imports = resolver.resolveImports(
        'User',
        [],
        explicitSubtypes: ['User'],
      );
      expect(imports, isEmpty);
    });

    test('sealed+generateSubtypes suppresses subtype imports', () {
      entity('admin');
      final imports = resolver.resolveImports(
        'User',
        [],
        explicitSubtypes: ['Admin'],
        generateSubtypes: true,
        isSealed: true,
      );
      expect(imports, isEmpty);
    });

    test('subtype with a colon prefix is cleaned', () {
      entity('admin');
      final imports = resolver.resolveImports(
        'User',
        [],
        explicitSubtypes: ['Admin:extra'],
      );
      expect(imports, contains("import '../admin/admin.dart';"));
    });

    test('\$\$-prefixed subtype equal to className is skipped', () {
      final imports = resolver.resolveImports(
        'User',
        [],
        explicitSubtypes: [r'$$User'],
      );
      expect(imports, isEmpty);
    });

    test('generateSubtypes alone does not suppress (needs sealed too)', () {
      entity('admin');
      final imports = resolver.resolveImports(
        'User',
        [],
        explicitSubtypes: ['Admin'],
        generateSubtypes: true,
        isSealed: false,
      );
      expect(imports, contains("import '../admin/admin.dart';"));
    });
  });

  group('resolveSubtypeImports', () {
    test('primitive field yields no imports', () {
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'id', type: 'int'),
      ]);
      expect(imports, isEmpty);
    });

    test('sibling entity on disk is imported', () {
      entity('country');
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'country', type: 'Country'),
      ]);
      expect(imports, contains("import '../country/country.dart';"));
    });

    test('unknown non-external type triggers the enums import', () {
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'role', type: 'Role'),
      ]);
      expect(imports, contains("import '../enums/index.dart';"));
    });

    test('external type with a sibling on disk is imported', () {
      entity('web_uri');
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'uri', type: 'WebUri', isExternal: true),
      ]);
      expect(imports, contains("import '../web_uri/web_uri.dart';"));
    });

    test('external type without a sibling is left to the user', () {
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'uri', type: 'WebUri', isExternal: true),
      ]);
      expect(imports, isEmpty);
    });

    test('\$\$-prefixed self-reference strips all dollars and is skipped', () {
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'self', type: r'$$Admin'),
      ]);
      expect(imports, isEmpty);
    });

    test('self-reference is skipped', () {
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'self', type: 'Admin'),
      ]);
      expect(imports, isEmpty);
    });
  });
}
