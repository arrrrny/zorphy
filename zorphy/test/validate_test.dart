import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

void main() {
  group('ProjectValidator', () {
    late Directory tempDir;
    late String tempPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('zorphy_test_');
      tempPath = tempDir.path;
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('reports error when pubspec.yaml is missing', () {
      final validator = ProjectValidator(projectDir: tempPath);
      final result = validator.validate();

      expect(result.hasErrors, isTrue);
      expect(
        result.findings.any(
          (f) => f.message.contains('pubspec.yaml not found'),
        ),
        isTrue,
      );
    });

    test('reports error when zorphy not in dependencies', () async {
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  some_other: ^1.0.0
''');

      final validator = ProjectValidator(projectDir: tempPath);
      final result = validator.validate();

      expect(result.hasErrors, isTrue);
      expect(
        result.findings.any(
          (f) => f.message.contains("'zorphy' not found in dependencies"),
        ),
        isTrue,
      );
    });

    test('passes pub check when zorphy is in dependencies', () async {
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

      final validator = ProjectValidator(projectDir: tempPath);
      final result = validator.validate();

      expect(
        result.findings.any(
          (f) => f.message.contains("'zorphy' not found in dependencies"),
        ),
        isFalse,
      );
      expect(
        result.findings.any(
          (f) => f.message.contains("'zorphy_annotation' not found"),
        ),
        isFalse,
      );
    });

    test('detects annotated file with missing generated files', () async {
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

      final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
      await File('${libDir.path}/user.dart').writeAsString('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'user.zorphy.dart';
part 'user.g.dart';

@ZorphyValue()
abstract class \$User {}
''');

      final validator = ProjectValidator(projectDir: tempPath);
      final result = validator.validate();

      expect(result.filesScanned, equals(1));
      final missingFindings = result.findings
          .where((f) => f.message.contains('does not exist'))
          .toList();
      // `.g.dart` is not a Zorphy output (#1019): only the zorphy part is
      // reported missing.
      expect(missingFindings, hasLength(1));
      expect(
        missingFindings.single.message,
        "Generated file 'user.zorphy.dart' does not exist",
      );
    });

    test('detects missing part directives', () async {
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
''');

      final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
      await File('${libDir.path}/product.dart').writeAsString('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$Product {}
''');

      final validator = ProjectValidator(projectDir: tempPath);
      final result = validator.validate();

      expect(
        result.findings.any(
          (f) => f.message.contains('Missing part directive'),
        ),
        isTrue,
      );
    });

    test(
      'no findings when project is valid with all generated files',
      () async {
        await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

        final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
        final libPath = libDir.path;

        final source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'order.zorphy.dart';
part 'order.g.dart';

@ZorphyValue()
abstract class \$Order {}
''';
        File('$libPath/order.dart')
          ..createSync()
          ..writeAsStringSync(source);

        File('$libPath/order.zorphy.dart').createSync();
        File('$libPath/order.g.dart').createSync();

        final validator = ProjectValidator(projectDir: tempPath);
        final result = validator.validate();

        expect(result.errorCount, equals(0));
        expect(result.findings, isEmpty);
      },
    );

    test('flags a multi-field identity concatenated into one String', () async {
      final libPath = '$tempPath/lib';
      Directory(libPath).createSync();
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.0.0
  zorphy_annotation: ^3.0.0
''');
      File('$libPath/catalog_item.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

// The anti-pattern issue #843 replaces: two fields of identity collapsed into
// one opaque String.
@ZorphyEntity(principalKey: #productKey)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  String get productKey;
}

class \$CatalogItemImpl implements \$CatalogItem {
  const \$CatalogItemImpl({required this.sellerId, required this.sku});

  @override
  final String sellerId;

  @override
  final String sku;

  @override
  String get productKey => '\$sellerId|\$sku';
}
''');
      File('$libPath/catalog_item.zorphy.dart').createSync();

      final result = ProjectValidator(projectDir: tempPath).validate();
      final finding = result.findings.singleWhere(
        (f) => f.message.contains('ZORPHY_E006'),
      );

      expect(finding.severity.name, 'warning');
      expect(finding.message, contains('sellerId + sku'));
      expect(
        finding.fixSuggestion,
        contains('principalKey: [#sellerId, #sku]'),
      );
    });

    test('flags a hierarchy still based on the untyped key map', () async {
      final libPath = '$tempPath/lib';
      Directory(libPath).createSync();
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.0.0
  zorphy_annotation: ^3.0.0
''');
      File('$libPath/catalog_item.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class \$CatalogItem implements ZorphyEntityBase<Map<String, Object?>> {
  String get sellerId;
  String get sku;
}
''');
      File('$libPath/catalog_item.zorphy.dart').createSync();

      final result = ProjectValidator(projectDir: tempPath).validate();
      final finding = result.findings.singleWhere(
        (f) => f.message.contains('ZORPHY_E007'),
      );

      expect(finding.severity.name, 'warning');
      expect(finding.message, contains('Map<String, Object?>'));
      expect(finding.fixSuggestion, contains('<Entity>Key'));
    });

    test('a composite principalKey list is not flagged', () async {
      final libPath = '$tempPath/lib';
      Directory(libPath).createSync();
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.0.0
  zorphy_annotation: ^3.0.0
''');
      File('$libPath/catalog_item.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
}
''');
      File('$libPath/catalog_item.zorphy.dart').createSync();

      final result = ProjectValidator(projectDir: tempPath).validate();
      expect(
        result.findings.where((f) => f.message.contains('ZORPHY_E006')),
        isEmpty,
      );
    });

    test(
      'literal text in the key expression is not a field reference',
      () async {
        // `'valid-'` contains the substring `id`: before the fix the literal
        // segment counted as evidence and a scalar key `'valid-$sku'` was
        // reported as the concatenation `id + sku`.
        final libPath = '$tempPath/lib';
        Directory(libPath).createSync();
        await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.0.0
  zorphy_annotation: ^3.0.0
''');
        File('$libPath/catalog_item.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: #productKey)
abstract class \$CatalogItem {
  String get id;
  String get sku;
  String get productKey;
}

class \$CatalogItemImpl implements \$CatalogItem {
  const \$CatalogItemImpl({required this.id, required this.sku});

  @override
  final String id;

  @override
  final String sku;

  @override
  String get productKey => 'valid-\$sku';
}
''');
        File('$libPath/catalog_item.zorphy.dart').createSync();

        final result = ProjectValidator(projectDir: tempPath).validate();
        expect(
          result.findings.where((f) => f.message.contains('ZORPHY_E006')),
          isEmpty,
        );
      },
    );

    test('warns when source is newer than generated file', () async {
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

      final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
      final libPath = libDir.path;

      // Create generated files first
      File('$libPath/item.zorphy.dart').createSync();
      File('$libPath/item.g.dart').createSync();

      // Wait to ensure different filesystem timestamps (1s minimum for ext4)
      await Future<void>.delayed(const Duration(seconds: 2));

      // Create source file after generated files (newer)
      final source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'item.zorphy.dart';
part 'item.g.dart';

@ZorphyValue()
abstract class \$Item {}
''';
      File('$libPath/item.dart')
        ..createSync()
        ..writeAsStringSync(source);

      final validator = ProjectValidator(projectDir: tempPath);
      final result = validator.validate();

      final staleFindings = result.findings
          .where(
            (f) =>
                f.severity == ValidationSeverity.warning &&
                f.message.contains('stale'),
          )
          .toList();
      // `.g.dart` is not a Zorphy output (#1019): only the zorphy part warns.
      expect(staleFindings, hasLength(1));
      expect(
        staleFindings.single.message,
        "'item.zorphy.dart' is stale (source is newer than generated)",
      );
    });

    test(
      'reports ZORPHY_E001 for an archetype without the \$ prefix',
      () async {
        await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

        final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
        final sourceFile = File('${libDir.path}/product.dart')
          ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'product.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class Product {
  String get id;
}
''');

        final result = ProjectValidator(projectDir: tempPath).validate();

        final finding = result.findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E001'),
        );
        expect(finding.message, contains('Invalid archetype declaration'));
        expect(finding.message, contains('product.dart'));
        expect(finding.message, contains('6:16'));
        expect(finding.fixSuggestion, contains('abstract class \$Product'));
        expect(finding.filePath, sourceFile.path);
      },
    );

    test(
      'reports ZORPHY_E001 for a prefixed archetype without the \$ prefix',
      () async {
        await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

        final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
        final sourceFile = File('${libDir.path}/product.dart')
          ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

part 'product.zorphy.dart';

@ZorphyValue()
abstract class \$Helper {}

@z.ZorphyEntity(principalKey: #id)
abstract class Product {
  String get id;
}
''');

        final result = ProjectValidator(projectDir: tempPath).validate();

        final finding = result.findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E001'),
        );
        expect(finding.message, contains('Invalid archetype declaration'));
        expect(finding.message, contains('product.dart'));
        expect(finding.fixSuggestion, contains('abstract class \$Product'));
        expect(finding.filePath, sourceFile.path);
      },
    );

    test('reports ZORPHY_E001 for a union without the \$ prefix', () async {
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

      final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
      final sourceFile = File('${libDir.path}/status.dart')
        ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'status.zorphy.dart';

@ZorphyUnion()
abstract class Status {}
''');

      final result = ProjectValidator(projectDir: tempPath).validate();

      final finding = result.findings.singleWhere(
        (f) => f.message.contains('ZORPHY_E001'),
      );
      expect(finding.message, contains('Invalid archetype declaration'));
      expect(finding.message, contains('status.dart'));
      expect(finding.fixSuggestion, contains('abstract class \$Status'));
      expect(finding.filePath, sourceFile.path);
    });

    test(
      'reports ZORPHY_E001 when only an aliased Zorphy annotation is used',
      () async {
        await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

        final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
        final sourceFile = File('${libDir.path}/product.dart')
          ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

part 'product.zorphy.dart';

@z.ZorphyEntity(principalKey: #id)
abstract class Product {
  String get id;
}
''');

        final result = ProjectValidator(projectDir: tempPath).validate();

        final finding = result.findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E001'),
        );
        expect(finding.message, contains('Invalid archetype declaration'));
        expect(finding.message, contains('product.dart'));
        expect(finding.fixSuggestion, contains('abstract class \$Product'));
        expect(finding.filePath, sourceFile.path);
      },
    );

    group('indexes (issue #996)', () {
      const pubspec = '''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.0.3
  zorphy_annotation: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''';

      Future<File> write(String content) async {
        await File('$tempPath/pubspec.yaml').writeAsString(pubspec);
        final file = File('$tempPath/lib/listing.dart');
        file.parent.createSync(recursive: true);
        await file.writeAsString(content);
        return file;
      }

      test('an index naming an undeclared field is an error', () async {
        final file = await write('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#missing)
abstract class \$Listing {
  String get id;
  String get sellerId;
}
''');

        final result = ProjectValidator(projectDir: tempPath).validate();
        final finding = result.findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E007'),
        );
        expect(finding.severity, ValidationSeverity.error);
        expect(finding.message, contains('missing'));
        expect(finding.filePath, file.path);
        expect(finding.fixSuggestion, isNotNull);
      });

      test(
        'an equality query with no covering index warns with a fix',
        () async {
          await write('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Listing {
  String get id;
  int get price;
}

void query() {
  ListingFields.price.equals(10);
}
''');

          final result = ProjectValidator(projectDir: tempPath).validate();
          final finding = result.findings.singleWhere(
            (f) => f.message.contains('no index covers'),
          );
          expect(finding.severity, ValidationSeverity.warning);
          expect(finding.message, contains('price'));
          expect(finding.fixSuggestion, contains('@ZorphyIndex'));
        },
      );

      test('a covering index silences the equality warning', () async {
        await write('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#price)
abstract class \$Listing {
  String get id;
  int get price;
}

void query() {
  ListingFields.price.equals(10);
}
''');

        final result = ProjectValidator(projectDir: tempPath).validate();
        expect(
          result.findings.where((f) => f.message.contains('no index covers')),
          isEmpty,
        );
      });

      test(
        'an index component declared only on a sibling impl class is an error',
        () async {
          await write('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#sellerId)
abstract class \$Listing {
  String get id;
}

abstract class _ListingImpl implements \$Listing {
  String get sellerId;
}
''');

          final result = ProjectValidator(projectDir: tempPath).validate();
          // `_ListingImpl` is an implementation detail, not the entity's field
          // contract: the generator resolves `sellerId` against `$Listing`
          // and rejects the index, so the validator must not accept it.
          final finding = result.findings.singleWhere(
            (f) => f.message.contains('ZORPHY_E007'),
          );
          expect(finding.severity, ValidationSeverity.error);
          expect(finding.message, contains('sellerId'));
        },
      );
    });

    test('ValidationResult.toString() formats correctly', () {
      final result = ValidationResult(
        findings: [
          ValidationFinding(
            message: 'test error',
            severity: ValidationSeverity.error,
            filePath: '/some/file.dart',
          ),
          ValidationFinding(
            message: 'test warning',
            severity: ValidationSeverity.warning,
          ),
        ],
        validatedDir: '/tmp/test',
        filesScanned: 5,
      );

      final output = result.toString();
      expect(output.contains('Zorphy Validation Report'), isTrue);
      expect(output.contains('1 error(s)'), isTrue);
      expect(output.contains('1 warning(s)'), isTrue);
      expect(output.contains('test error'), isTrue);
      expect(output.contains('test warning'), isTrue);
    });
  });
}
