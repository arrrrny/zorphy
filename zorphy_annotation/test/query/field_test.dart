import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

File _findPackageConfig() {
  var dir = Directory.current;
  while (true) {
    final candidate = File('${dir.path}/.dart_tool/package_config.json');
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      fail('could not locate .dart_tool/package_config.json from ${Directory.current.path}');
    }
    dir = parent;
  }
}

final class Item {
  final int value;
  final String? name;

  const Item(this.value, this.name);
}

final Field<Item, int> value = Field<Item, int>('value', (i) => i.value);
final Field<Item, String?> name = Field<Item, String?>('name', (i) => i.name);

/// A descriptor-only field: no getter, so it cannot be evaluated in memory.
final Field<Item, String> noGetter = Field<Item, String>('noGetter');

class _Entity {
  const _Entity(this.v);
  final int v;
}

final class FieldItem {
  final int quantity;

  const FieldItem(this.quantity);
}

void main() {
  group('readField (the shared safe field read)', () {
    test('reads the field value through the getter', () {
      expect(readField(value, const Item(7, 'a')), 7);
      expect(readField(name, const Item(1, null)), isNull);
    });

    test('a getter-less field throws a StateError naming the field', () {
      expect(
        () => readField(noGetter, const Item(1, 'x')),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('noGetter'),
          ),
        ),
      );
    });

    test('a present getter returning null is not a missing getter', () {
      final nullable = Field<Item, String?>('nullable', (i) => i.name);
      expect(readField(nullable, const Item(1, null)), isNull);
    });
  });

  group('Field', () {
    test('stores the name and exposes the read/write accessors', () {
      final field = Field<_Entity, int>(
        'age',
        (e) => e.v,
        (e, v) => _Entity(v as int),
      );
      expect(field.name, 'age');
      expect(field.getValue!(_Entity(7)), 7);
      expect(field.setValue!(_Entity(1), 42).v, 42);
    });

    test('getValue/setValue are null when not supplied', () {
      final field = Field<_Entity, int>('age');
      expect(field.getValue, isNull);
      expect(field.setValue, isNull);
    });

    test('a read-only field (getValue only) leaves setValue null', () {
      final field = Field<_Entity, int>('age', (e) => e.v);
      expect(field.getValue!(_Entity(3)), 3);
      expect(field.setValue, isNull);
    });

    test('aliases Field and preserves name and read/write accessors', () {
      final Field<FieldItem, int> field = ZorphyDescriptorField<FieldItem, int>(
        'quantity',
        (item) => item.quantity,
        (item, value) => FieldItem(value as int),
      );

      expect(field.name, 'quantity');
      expect(field.getValue!(const FieldItem(7)), 7);
      expect(field.setValue!(const FieldItem(1), 8).quantity, 8);
    });

    test('supports const descriptor-only fields', () {
      const ZorphyDescriptorField<FieldItem, int> field =
          ZorphyDescriptorField<FieldItem, int>('quantity');

      expect(field.name, 'quantity');
      expect(field.getValue, isNull);
      expect(field.setValue, isNull);
    });
  });

  group('ZorphyDescriptorField', () {
    test('aliases Field and preserves name and read/write accessors', () {
      final Field<FieldItem, int> field = ZorphyDescriptorField<FieldItem, int>(
        'quantity',
        (item) => item.quantity,
        (item, value) => FieldItem(value as int),
      );

      expect(field.name, 'quantity');
      expect(field.getValue!(const FieldItem(7)), 7);
      expect(field.setValue!(const FieldItem(1), 8).quantity, 8);
    });

    test('supports const descriptor-only fields', () {
      const ZorphyDescriptorField<FieldItem, int> field =
          ZorphyDescriptorField<FieldItem, int>('quantity');

      expect(field.name, 'quantity');
      expect(field.getValue, isNull);
      expect(field.setValue, isNull);
    });
  });

  group('barrel does not export bare Field (#1746)', () {
    test(
      'importing zorphy_annotation alongside another Field class compiles cleanly',
      () {
        final tempDir = Directory.systemTemp.createTempSync('zorphy_1746_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final sourceConfig = _findPackageConfig();
        final decoded =
            jsonDecode(sourceConfig.readAsStringSync()) as Map<String, Object?>;
        final packages = decoded['packages']! as List<Object?>;
        final baseUri = sourceConfig.parent.uri;
        for (final entry in packages) {
          final map = entry! as Map<String, Object?>;
          final rootUri = Uri.parse(map['rootUri']! as String);
          if (!rootUri.isAbsolute) {
            map['rootUri'] = baseUri.resolveUri(rootUri).toString();
          }
        }
        Directory('${tempDir.path}/.dart_tool').createSync();
        File(
          '${tempDir.path}/.dart_tool/package_config.json',
        ).writeAsStringSync(jsonEncode(decoded));

        File('${tempDir.path}/other_field.dart').writeAsStringSync(
          'class Field {\n  const Field(this.name);\n  final String name;\n}\n',
        );
        final probe = File('${tempDir.path}/probe.dart')
          ..writeAsStringSync(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'other_field.dart';\n"
            "Field makeField() => const Field('ok');\n"
            'ZorphyDescriptorField<String, int> makeDescriptor() =>\n'
            "    const ZorphyDescriptorField<String, int>('length');\n",
          );

        final result = Process.runSync(
          Platform.resolvedExecutable,
          ['--suppress-analytics', 'analyze', '--fatal-infos', probe.path],
          workingDirectory: tempDir.path,
        );
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
      },
    );
  });
}
