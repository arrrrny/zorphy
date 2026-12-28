// Strict paired test for `zorphy/lib/src/cli/services/import_resolver.dart`
// (pairing gate, issue #1118).
//
// Regression for issue #1421: ImportResolver treated ANY `$`-prefixed field
// type as a local zorro sibling and emitted a relative import, even when the
// type was umbrella-provided (e.g. `$ZfaMoney` from the zuraffa_core barrel,
// which has no local entity directory). That emitted the broken
// `import '../zfa_money/zfa_money.dart';` into regenerated zorro hosts
// (analyzer `uri_does_not_exist`). The resolver must now emit the umbrella
// barrel import for a `$`-prefixed type with no local sibling directory, and
// keep the relative import only for a genuine local sibling.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';
import 'package:zorphy/src/cli/services/import_resolver.dart';

/// The zuraffa_core umbrella barrel — where umbrella-provided field types
/// (e.g. `ZfaMoney`) are declared.
const String _umbrellaImport =
    "import 'package:zuraffa_core/zuraffa_core.dart';";

void main() {
  late Directory tmp;
  late ImportResolver resolver;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_ir_umbrella_');
    resolver = ImportResolver(baseOutputDir: tmp.path);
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
        // zuraffa_core umbrella, not the entity tree. Pre-fix this emitted
        // the broken ../zfa_money/zfa_money.dart (issue #1421).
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
      // does NOT make it umbrella-provided — it is local, so the relative
      // import must be preserved and resolve once the sibling exists.
      // Pre-fix this wrongly emitted the umbrella (umbrella-everything).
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
}
