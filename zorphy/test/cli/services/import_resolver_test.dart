// Strict paired test for `zorphy/lib/src/cli/services/import_resolver.dart`
// (pairing gate, issue #1118).
//
// Regression for issue #1421: ImportResolver treated ANY `$`-prefixed field
// type as a local zorro sibling and emitted a relative import, even when the
// type was umbrella-provided (e.g. `$ZfaMoney` from the zuraffa_core barrel,
// which has no local entity directory). The resolver must emit the umbrella
// barrel import for a `$`-prefixed type with no local sibling directory, and
// keep the relative import only for a genuine local sibling / forward ref.
//
// Criterion 4 (issue #1456): the umbrella type set is NOT hardcoded. These
// tests install a throwaway zuraffa_core package (lib + package_config) and
// assert the resolver DISCOVERS its types by scanning — including a type
// that is not in any old hardcoded list — and that an explicit
// `UmbrellaConfig.types` / custom `packageName` override works, and that a
// `$` type with no umbrella and no sibling is still a local forward ref.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';
import 'package:zorphy/src/cli/services/import_resolver.dart';

/// The zuraffa_core umbrella barrel — where umbrella-provided field types
/// (e.g. `ZfaMoney`) are declared.
const String _umbrellaImport =
    "import 'package:zuraffa_core/zuraffa_core.dart';";

/// Writes one package per entry ([packages] name -> declared class names)
/// under [root] plus a `.dart_tool/package_config.json` mapping all of them,
/// and returns the package_config path. Each call REPLACES the config for
/// [root] (tests isolate per temp dir, so this is unambiguous).
String _writePackages(Directory root, Map<String, List<String>> packages) {
  final entries = <String>[];
  packages.forEach((packageName, classes) {
    final libDir = Directory(p.join(root.path, packageName, 'lib'))
      ..createSync(recursive: true);
    final body = StringBuffer();
    for (final c in classes) {
      body.writeln('class $c {');
      body.writeln('  const $c();');
      body.writeln('}');
    }
    File(p.join(libDir.path, '$packageName.dart'))
        .writeAsStringSync(body.toString());
    entries.add('''
    {
      "name": "$packageName",
      "rootUri": "../$packageName",
      "packageUri": "lib/",
      "languageVersion": "2.12"
    }''');
  });
  final dotTool = Directory(p.join(root.path, '.dart_tool'))
    ..createSync(recursive: true);
  final configPath = p.join(dotTool.path, 'package_config.json');
  File(
    configPath,
  ).writeAsStringSync('{\n  "packages": [\n${entries.join(',\n')}\n  ]\n}\n');
  return configPath;
}

/// Builds an isolated temp dir containing [packages] and runs [body] with
/// its baseOutputDir + package_config path, so the body can construct
/// resolvers with any umbrella config. Cleans up afterwards.
void _withUmbrella(
  Map<String, List<String>> packages,
  void Function(String baseOutputDir, String packageConfigPath) body,
) {
  final dir = Directory.systemTemp.createTempSync('zorphy_ir_hook_');
  final config = _writePackages(dir, packages);
  try {
    body(dir.path, config);
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void main() {
  late Directory tmp;
  late ImportResolver resolver;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_ir_umbrella_');
    // A zuraffa_core fixture declaring ZfaMoney (classic) and
    // ZfaBrandNewArchetype (deliberately NOT in any old hardcoded list) but
    // NOT Customer (a local forward reference).
    final config = _writePackages(tmp, {
      'zuraffa_core': ['ZfaMoney', 'ZfaBrandNewArchetype'],
    });
    resolver = ImportResolver(
      baseOutputDir: tmp.path,
      packageConfigPath: config,
    );
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  void sibling(String name) {
    Directory(p.join(tmp.path, name)).createSync(recursive: true);
  }

  group('resolveImports — umbrella-provided \$-#1421', () {
    test(
      'umbrella-provided \$ZfaMoney with no local sibling emits the umbrella, '
      'not a relative import',
      () {
        // No zfa_money/ sibling directory: ZfaMoney comes from the
        // zuraffa_core umbrella (discovered by scanning the installed
        // package), not the entity tree (issue #1421).
        final imports = resolver.resolveImports('CartLine', [
          const FieldDefinition(name: 'total', type: r'$ZfaMoney'),
        ]);

        expect(
          imports,
          isNot(contains("import '../zfa_money/zfa_money.dart';")),
          reason:
              'An umbrella-provided \$ -type must not get a local-sibling '
              'relative import (issue #1421).',
        );
        expect(imports, contains(_umbrellaImport));
      },
    );

    test('discovers an umbrella type that is NOT in any old hardcoded list '
        '(criterion 4 data-driven scan)', () {
      // ZfaBrandNewArchetype is deliberately absent from the former
      // hardcoded 41-name set: the resolver must still treat it as
      // umbrella-provided by scanning the installed package.
      final imports = resolver.resolveImports('CartLine', [
        const FieldDefinition(name: 'newType', type: r'$ZfaBrandNewArchetype'),
      ]);

      expect(
        imports,
        isNot(
          contains(
            'import \'../zfa_brand_new_archetype/zfa_brand_new_archetype.dart\';',
          ),
        ),
        reason: 'A scanned umbrella type must not get a relative import.',
      );
      expect(imports, contains(_umbrellaImport));
    });

    test(
      '\$ -prefixed type with a sibling directory still resolves as a sibling '
      'and does not also pull the umbrella',
      () {
        sibling('zfa_money');
        final imports = resolver.resolveImports('CartLine', [
          const FieldDefinition(name: 'total', type: r'$ZfaMoney'),
        ]);

        expect(imports, contains("import '../zfa_money/zfa_money.dart';"));
        expect(
          imports,
          isNot(contains(_umbrellaImport)),
          reason: 'A genuine local sibling must not also import the umbrella.',
        );
      },
    );

    test(
      'non-\$ unknown type without a sibling still triggers the enums import '
      '(no overreach)',
      () {
        final imports = resolver.resolveImports('CartLine', [
          const FieldDefinition(name: 'role', type: 'Role'),
        ]);
        expect(imports, contains("import '../enums/index.dart';"));
        expect(imports, isNot(contains(_umbrellaImport)));
      },
    );
  });

  group('resolveSubtypeImports — umbrella-provided \$-#1421', () {
    test(
      'umbrella-provided \$ZfaMoney subtype field with no local sibling emits '
      'the umbrella, not a relative import',
      () {
        final imports = resolver.resolveSubtypeImports('Admin', 'User', [
          const FieldDefinition(name: 'total', type: r'$ZfaMoney'),
        ]);

        expect(
          imports,
          isNot(contains("import '../zfa_money/zfa_money.dart';")),
          reason: 'Same umbrella rule as resolveImports (issue #1421).',
        );
        expect(imports, contains(_umbrellaImport));
      },
    );

    test('\$ -prefixed sibling with a directory still resolves as a sibling in '
        'subtypes', () {
      sibling('zfa_money');
      final imports = resolver.resolveSubtypeImports('Admin', 'User', [
        const FieldDefinition(name: 'total', type: r'$ZfaMoney'),
      ]);

      expect(imports, contains("import '../zfa_money/zfa_money.dart';"));
      expect(imports, isNot(contains(_umbrellaImport)));
    });
  });

  group('local forward references keep the relative import (review #1422)', () {
    test('\$Customer (a local entity created later) with no sibling directory '
        'keeps the relative import, not the umbrella', () {
      // No customer/ directory yet: Customer is a forward reference that
      // will be created later (FieldNormalizer #308). A missing directory
      // does NOT make it umbrella-provided — it is not in the installed
      // zuraffa_core fixture, so the relative import is preserved.
      final imports = resolver.resolveImports('Order', [
        const FieldDefinition(name: 'customer', type: r'$Customer'),
      ]);

      expect(imports, contains("import '../customer/customer.dart';"));
      expect(
        imports,
        isNot(contains(_umbrellaImport)),
        reason:
            'A local forward reference must not be classified as '
            'umbrella-provided (review #1422).',
      );
    });

    test('\$Customer subtype forward reference with no sibling keeps the '
        'relative import, not the umbrella', () {
      final imports = resolver.resolveSubtypeImports('Order', 'Base', [
        const FieldDefinition(name: 'customer', type: r'$Customer'),
      ]);

      expect(imports, contains("import '../customer/customer.dart';"));
      expect(
        imports,
        isNot(contains(_umbrellaImport)),
        reason: 'Same local-forward-reference rule in subtypes (review #1422).',
      );
    });
  });

  group('criterion 4 — optional config hook', () {
    test('an explicit umbrella.types override works without a scan', () {
      // A config with NO zuraffa_core, plus explicit types: the override
      // must win with no scanning.
      _withUmbrella(
        {
          'some_other_pkg': ['Something'],
        },
        (base, config) {
          final resolved = ImportResolver(
            baseOutputDir: base,
            umbrella: const UmbrellaConfig(types: {'ZfaExplicitOnly'}),
            packageConfigPath: config,
          );
          expect(
            resolved.resolveImports('Order', [
              const FieldDefinition(name: 'x', type: r'$ZfaExplicitOnly'),
            ]),
            contains(_umbrellaImport),
            reason: 'An explicit umbrella type must use the default barrel.',
          );
          final forward = resolved.resolveImports('Order', [
            const FieldDefinition(name: 'c', type: r'$Customer'),
          ]);
          expect(forward, contains("import '../customer/customer.dart';"));
          expect(
            forward,
            isNot(contains(_umbrellaImport)),
            reason: 'A type not in the explicit set is a forward reference.',
          );
        },
      );
    });

    test('a custom umbrella packageName is honoured', () {
      // A different umbrella package (my_core) with its own types; the
      // resolver must scan THAT package, not zuraffa_core.
      _withUmbrella(
        {
          'my_core': ['MyThing'],
          'zuraffa_core': ['ZfaMoney'],
        },
        (base, config) {
          final custom = ImportResolver(
            baseOutputDir: base,
            umbrella: const UmbrellaConfig(packageName: 'my_core'),
            packageConfigPath: config,
          );
          expect(
            custom.resolveImports('Order', [
              const FieldDefinition(name: 'm', type: r'$MyThing'),
            ]),
            contains("import 'package:my_core/my_core.dart';"),
            reason:
                'A custom umbrella package must be scanned and its '
                'barrel used.',
          );
          // zuraffa_core types are NOT umbrella under the my_core hook.
          expect(
            custom.resolveImports('Order', [
              const FieldDefinition(name: 'z', type: r'$ZfaMoney'),
            ]),
            contains("import '../zfa_money/zfa_money.dart';"),
            reason:
                'A zuraffa_core type must not be umbrella under another '
                'umbrella.',
          );
        },
      );
    });

    test('umbrella not installed and no explicit types -> forward reference '
        '(no hardcoded fallback)', () {
      // A package config with no zuraffa_core at all: the resolver must not
      // guess the old hardcoded list — ZfaMoney becomes a forward ref.
      _withUmbrella(
        {
          'other_pkg': ['Something'],
        },
        (base, config) {
          final noUmbrella = ImportResolver(
            baseOutputDir: base,
            packageConfigPath: config,
          );
          final imports = noUmbrella.resolveImports('Order', [
            const FieldDefinition(name: 'x', type: r'$ZfaMoney'),
          ]);
          expect(
            imports,
            contains("import '../zfa_money/zfa_money.dart';"),
            reason:
                'With no installed umbrella and no explicit types, a \$ type '
                'is a local forward reference (the #1422 safe direction) — the '
                'hardcoded 41-name list must not rescue it.',
          );
          expect(imports, isNot(contains(_umbrellaImport)));
        },
      );
    });
  });

  // Review of #1497, #19/#20 — absolute file:// rootUri resolution and
  // invalid-file skipping during the umbrella scan.
  group('umbrella scan robustness (review #1497)', () {
    test('an absolute file:// rootUri resolves to the umbrella root (#19)', () {
      final dir = Directory.systemTemp.createTempSync('zorphy_ir_absuri_');
      final coreLib = Directory('${dir.path}/zuraffa_core/lib')
        ..createSync(recursive: true);
      File('${coreLib.path}/zuraffa_core.dart')
          .writeAsStringSync('class ZfaMoney { const ZfaMoney(); }\n');
      final absRoot = Uri.file('${dir.path}/zuraffa_core').toString();
      Directory('${dir.path}/.dart_tool').createSync(recursive: true);
      File('${dir.path}/.dart_tool/package_config.json').writeAsStringSync('''
{
  "packages": [
    {
      "name": "zuraffa_core",
      "rootUri": "$absRoot",
      "packageUri": "lib/",
      "languageVersion": "2.12"
    }
  ]
}
''');
      try {
        final resolver = ImportResolver(
          baseOutputDir: dir.path,
          packageConfigPath: '${dir.path}/.dart_tool/package_config.json',
        );
        final imports = resolver.resolveImports('CartLine', [
          const FieldDefinition(name: 'total', type: r'$ZfaMoney'),
        ]);
        expect(
          imports,
          contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
          reason:
              'an absolute file:// rootUri must resolve to the umbrella root',
        );
        expect(
          imports,
          isNot(contains("import '../zfa_money/zfa_money.dart';")),
        );
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test(
      'a syntactically invalid umbrella file is skipped, not fatal (#20)',
      () {
        final dir = Directory.systemTemp.createTempSync('zorphy_ir_invalid_');
        final coreLib = Directory('${dir.path}/zuraffa_core/lib')
          ..createSync(recursive: true);
        File('${coreLib.path}/zuraffa_core.dart')
            .writeAsStringSync('class ZfaMoney { const ZfaMoney(); }\n');
        File('${coreLib.path}/broken.dart').writeAsStringSync(
          'class Broken {\n  void m() {\n', // unclosed — a syntax error
        );
        Directory('${dir.path}/.dart_tool').createSync(recursive: true);
        File('${dir.path}/.dart_tool/package_config.json').writeAsStringSync('''
{
  "packages": [
    { "name": "zuraffa_core", "rootUri": "../zuraffa_core", "packageUri": "lib/", "languageVersion": "2.12" }
  ]
}
''');
        try {
          final resolver = ImportResolver(
            baseOutputDir: dir.path,
            packageConfigPath: '${dir.path}/.dart_tool/package_config.json',
          );
          final imports = resolver.resolveImports('CartLine', [
            const FieldDefinition(name: 'total', type: r'$ZfaMoney'),
          ]);
          expect(
            imports,
            contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
            reason: 'the invalid file must be skipped, not abort the scan',
          );
        } finally {
          dir.deleteSync(recursive: true);
        }
      },
    );
  });

  // #1582: the field-import loop is factored into one shared private helper
  // (_resolveFieldImports). Both public entry points must stay in lockstep —
  // this is the dedup invariant, asserted directly (beyond each method's
  // existing per-branch tests).
  group('field-import dedup parity (#1582)', () {
    test(
      'resolveImports and resolveSubtypeImports agree on a mixed field set',
      () {
        sibling('zfa_money'); // a local sibling for $ZfaMoney
        final fields = [
          const FieldDefinition(
            name: 'money',
            type: r'$ZfaMoney',
          ), // sibling dir
          const FieldDefinition(
            name: 'brand',
            type: r'$ZfaBrandNewArchetype',
          ), // umbrella, no sibling
          const FieldDefinition(
            name: 'customer',
            type: r'$Customer',
          ), // local forward ref, no sibling, not umbrella
          const FieldDefinition(
            name: 'role',
            type: 'Role',
          ), // unresolved -> enums
          const FieldDefinition(
            name: 'raw',
            type: 'Uint8List',
          ), // typed_data tail
        ];
        final a = resolver.resolveImports('CartLine', fields);
        final b = resolver.resolveSubtypeImports('Admin', 'User', fields);
        expect(
          b.difference(a),
          isEmpty,
          reason:
              'resolveSubtypeImports must not add imports resolveImports '
              'lacks (issue #1582 shared helper).',
        );
        expect(
          a.difference(b),
          isEmpty,
          reason:
              'resolveImports must not add imports resolveSubtypeImports '
              'lacks (issue #1582 shared helper).',
        );
        // And the expected imports are all present on both:
        expect(a, contains("import '../zfa_money/zfa_money.dart';"));
        expect(a, contains(_umbrellaImport)); // ZfaBrandNewArchetype umbrella
        expect(
          a,
          contains("import '../customer/customer.dart';"),
        ); // forward ref
        expect(a, contains("import '../enums/index.dart';")); // Role unresolved
        expect(a, contains("import 'dart:typed_data';")); // Uint8List tail
      },
    );
  });

  // Issue #1576: the umbrella scan must not follow symlinks (loops/escapes),
  // and `dart:typed_data` must be emitted on an exact `Uint8List` type token,
  // not a substring match (a custom `MyUint8ListWrapper` must not import it).
  group('issue #1576 — symlink traversal disabled & exact Uint8List match', () {
    test('a symlinked directory escaping the umbrella lib is not scanned', () {
      // A real umbrella lib with one legit type, plus an OUTSIDE directory
      // reachable only through a symlink inside the umbrella lib: the scan
      // must not follow the link (symlink escape / loop risk).
      final dir = Directory.systemTemp.createTempSync('zorphy_ir_symlink_');
      try {
        final config = _writePackages(dir, {
          'zuraffa_core': ['ZfaMoney'],
        });
        final outside = Directory('${dir.path}/outside')
          ..createSync(recursive: true);
        File('${outside.path}/escaped.dart')
            .writeAsStringSync('class EscapedType { const EscapedType(); }\n');
        Link('${dir.path}/zuraffa_core/lib/escaped_link')
            .createSync(outside.path);
        final types = resolveUmbrellaTypes(
          const UmbrellaConfig(packageName: 'zuraffa_core'),
          packageConfigPath: config,
        );
        expect(
          types,
          isNot(contains('EscapedType')),
          reason:
              'the umbrella scan must not follow symlinks out of the umbrella '
              'lib (issue #1576)',
        );
        expect(
          types,
          contains('ZfaMoney'),
          reason: 'real umbrella types are still discovered',
        );
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test(
      'a custom MyUint8ListWrapper field does not import dart:typed_data',
      () {
        // The old substring match (`f.type.contains('Uint8List')`) fired on the
        // custom type's name; the exact type token must not (#1576).
        final imports = resolver.resolveImports('Wrapper', [
          const FieldDefinition(name: 'data', type: 'MyUint8ListWrapper'),
        ]);
        expect(
          imports,
          isNot(contains("import 'dart:typed_data';")),
          reason: 'MyUint8ListWrapper is not the dart:typed_data type (#1576).',
        );
      },
    );

    test('resolveSubtypeImports has the same false-positive fix', () {
      final imports = resolver.resolveSubtypeImports('Base', 'Derived', [
        const FieldDefinition(name: 'data', type: 'MyUint8ListWrapper'),
      ]);
      expect(
        imports,
        isNot(contains("import 'dart:typed_data';")),
        reason: 'same exact-token rule in subtype resolution (#1576).',
      );
    });

    test(
      'a real Uint8List field still imports dart:typed_data (no over-reach)',
      () {
        expect(
          resolver.resolveImports('X', [
            const FieldDefinition(name: 'd', type: 'Uint8List'),
          ]),
          contains("import 'dart:typed_data';"),
        );
      },
    );

    test('a nullable Uint8List? field still imports dart:typed_data', () {
      expect(
        resolver.resolveImports('X', [
          const FieldDefinition(name: 'd', type: 'Uint8List?'),
        ]),
        contains("import 'dart:typed_data';"),
      );
    });

    test('Uint8List inside a generic still imports dart:typed_data', () {
      expect(
        resolver.resolveImports('X', [
          const FieldDefinition(name: 'd', type: 'List<Uint8List>'),
        ]),
        contains("import 'dart:typed_data';"),
      );
    });
  });
}
