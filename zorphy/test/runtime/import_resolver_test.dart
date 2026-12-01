// Mutation-coverage suite for the CLI import resolver (specs/440 row 64).
// Real sibling-entity directories under systemTemp (no process spawns) drive
// every arm of both resolution passes, including the enum fallback and the
// subtype/sealed suppression.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';
import 'package:zorphy/src/cli/services/import_resolver.dart';

void main() {
  late Directory root;
  late String outDir;

  setUp(() {
    root = Directory.systemTemp.createTempSync('r64_');
    outDir = root.path;
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  void makeSibling(String name) {
    Directory('$outDir/$name').createSync(recursive: true);
  }

  Set<String> resolve(
    List<FieldDefinition> fields, {
    String className = 'Order',
    String? extendsInterface,
    List<String>? explicitSubtypes,
    bool generateSubtypes = false,
    bool isSealed = false,
  }) {
    return ImportResolver(baseOutputDir: outDir).resolveImports(
      className,
      fields,
      extendsInterface: extendsInterface,
      explicitSubtypes: explicitSubtypes,
      generateSubtypes: generateSubtypes,
      isSealed: isSealed,
    );
  }

  group('resolveImports field arms', () {
    test(r'dollar-prefixed type imports without any on-disk sibling', () {
      final imports = resolve([
        const FieldDefinition(name: 'country', type: r'$Country'),
      ]);
      expect(imports, {"import '../country/country.dart';"});
    });

    test('on-disk sibling resolves by snake-cased directory', () {
      makeSibling('line_item');
      final imports = resolve([
        const FieldDefinition(name: 'item', type: 'LineItem'),
      ]);
      expect(imports, {"import '../line_item/line_item.dart';"});
    });

    test('unknown non-external type triggers the enum import', () {
      final imports = resolve([
        const FieldDefinition(name: 'status', type: 'Status'),
      ]);
      expect(imports, {"import '../enums/index.dart';"});
    });

    test('external type with a local sibling is imported', () {
      makeSibling('user');
      final imports = resolve([
        const FieldDefinition(name: 'buyer', type: 'User', isExternal: true),
      ]);
      expect(imports, {"import '../user/user.dart';"});
    });

    test('external type with no sibling imports nothing', () {
      final imports = resolve([
        const FieldDefinition(name: 'url', type: 'WebUri', isExternal: true),
      ]);
      expect(imports, isEmpty);
    });

    test('self-references and primitives are skipped entirely', () {
      expect(
        resolve([
          const FieldDefinition(name: 'next', type: 'Order'),
          const FieldDefinition(name: 'id', type: 'String'),
        ]),
        isEmpty,
      );
    });

    test('generic nullable types resolve their element refs', () {
      final imports = resolve([
        const FieldDefinition(name: 'countries', type: r'List<$Country?>'),
      ]);
      expect(imports, {"import '../country/country.dart';"});
    });

    test('duplicate references collapse in the set', () {
      final imports = resolve([
        const FieldDefinition(name: 'a', type: r'$Country'),
        const FieldDefinition(name: 'b', type: r'List<$Country>'),
      ]);
      expect(imports.length, 1);
    });

    test(r'dollar-written self-reference is stripped before className check', () {
      // Kills the `r'^\$+'`→`r'^\$-'` regex mutant: unstripped `$Order` would
      // pass the != className gate and take the startsWith(r'$') import arm.
      expect(
        resolve([const FieldDefinition(name: 'prev', type: r'$Order')]),
        isEmpty,
      );
    });
  });

  group('resolveImports structural arms', () {
    test('extendsInterface imports its snake-cased sibling', () {
      final imports = resolve(const [], extendsInterface: 'AuditTrail');
      expect(imports, {"import '../audit_trail/audit_trail.dart';"});
    });

    test('extendsInterface dollars are stripped', () {
      final imports = resolve(const [], extendsInterface: r'$Base');
      expect(imports, {"import '../base/base.dart';"});
    });

    test('extendsInterface equal to the class is skipped', () {
      final imports = resolve(const [], extendsInterface: 'Order');
      expect(imports, isEmpty);
    });

    test('explicit subtypes import each non-self entry, alias-aware', () {
      final imports = resolve(
        const [],
        explicitSubtypes: ['Car:car', 'Bike', 'Order'],
      );
      expect(imports, {
        "import '../car/car.dart';",
        "import '../bike/bike.dart';",
      });
    });

    test(
      'sealed generation suppresses subtype imports only when both flags',
      () {
        List<String> subtypes() => ['Car'];
        expect(
          resolve(
            const [],
            explicitSubtypes: subtypes(),
            generateSubtypes: true,
            isSealed: true,
          ),
          isEmpty,
        );
        expect(
          resolve(
            const [],
            explicitSubtypes: subtypes(),
            generateSubtypes: true,
          ),
          {"import '../car/car.dart';"},
        );
        expect(
          resolve(const [], explicitSubtypes: subtypes(), isSealed: true),
          {"import '../car/car.dart';"},
        );
      },
    );

    test('null subtype list adds nothing', () {
      expect(resolve(const []), isEmpty);
    });

    test(r'dollar-written self names are stripped in both structural arms', () {
      // Kills the `r'^\$+'`→`r'^\$-'` mutants at the extendsInterface and
      // explicitSubtypes strips: an unstripped leading `$` would slip past the
      // `!= className` guard and emit an import for the class itself.
      expect(resolve(const [], extendsInterface: r'$Order'), isEmpty);
      expect(resolve(const [], explicitSubtypes: [r'$Order']), isEmpty);
      expect(resolve(const [], explicitSubtypes: [r'$Order:order']), isEmpty);
    });
  });

  group('resolveSubtypeImports', () {
    Set<String> resolveSub(
      List<FieldDefinition> fields, {
      String className = 'Car',
      String parentClassName = 'Vehicle',
    }) {
      return ImportResolver(
        baseOutputDir: outDir,
      ).resolveSubtypeImports(className, parentClassName, fields);
    }

    test('on-disk sibling resolves', () {
      makeSibling('wheel');
      expect(resolveSub([const FieldDefinition(name: 'w', type: 'Wheel')]), {
        "import '../wheel/wheel.dart';",
      });
    });

    test('external sibling resolves, external unknown imports nothing', () {
      makeSibling('user');
      expect(
        resolveSub([
          const FieldDefinition(name: 'owner', type: 'User', isExternal: true),
          const FieldDefinition(name: 'url', type: 'WebUri', isExternal: true),
        ]),
        {"import '../user/user.dart';"},
      );
    });

    test('unknown non-external type triggers the enum import', () {
      expect(
        resolveSub([const FieldDefinition(name: 'trim', type: 'TrimLevel')]),
        {"import '../enums/index.dart';"},
      );
    });

    test(r'dollar-prefixed type takes the enum fallback (no $ match)', () {
      // NOTE: the subtype pass guards `typeRef.startsWith(r'\$')` with a
      // literal backslash, which never matches a real `$` prefix, so a
      // dollar-prefixed type with no on-disk sibling falls into the enum
      // import instead of the entity import. Pinned as-is for row 64; a
      // behavior fix would be a separate change.
      expect(
        resolveSub([const FieldDefinition(name: 'c', type: r'$Country')]),
        {"import '../enums/index.dart';"},
      );
    });

    test('self-reference and primitives are skipped', () {
      expect(
        resolveSub([
          const FieldDefinition(name: 'me', type: 'Car'),
          const FieldDefinition(name: 'id', type: 'String'),
        ]),
        isEmpty,
      );
    });

    test(r'subtype self-reference with a leading $ is stripped too', () {
      // Kills the fourth `r'^\$+'`→`r'^\$-'` mutant: unstripped, `$Car` misses
      // the `== className` skip and falls through to the enum import.
      expect(
        resolveSub([const FieldDefinition(name: 'me', type: r'$Car')]),
        isEmpty,
      );
    });
  });
}
