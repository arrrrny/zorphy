import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/zorphy.dart';

void main() {
  group('EntityCreator source emission', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('zorphy_382_');
    });

    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    test('enum barrel is emitted as a sorted Dart library', () async {
      final creator = EntityCreator(baseOutputDir: tmp.path);
      for (final config in [
        EnumConfig(name: 'Zebra', values: ['Z'], outputDir: tmp.path),
        EnumConfig(name: 'Alpha', values: ['A'], outputDir: tmp.path),
      ]) {
        final result = await creator.createEnum(config);
        expect(result.isSuccess, isTrue, reason: result.error);
      }

      final source = await File(
        p.join(tmp.path, 'enums', 'index.dart'),
      ).readAsString();
      expect(source, contains('library enums;'));
      expect(source, contains("export 'alpha.dart';"));
      expect(source, contains("export 'zebra.dart';"));
      expect(
        source.indexOf("export 'alpha.dart';"),
        lessThan(source.indexOf("export 'zebra.dart';")),
      );
      expect(parseString(content: source).errors, isEmpty);
    });

    test(
      'addFields emits getters and preserves the surrounding source',
      () async {
        final entityDir = Directory(p.join(tmp.path, 'todo'));
        await entityDir.create(recursive: true);
        final file = File(p.join(entityDir.path, 'todo.dart'));
        await file.writeAsString('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

abstract class \$Todo {
  String get id;
}
''');

        final result = await EntityCreator(baseOutputDir: tmp.path)
            .addFields('Todo', [
              FieldDefinition(name: 'title', type: 'String', jsonName: "a'b"),
              FieldDefinition(name: 'count', type: 'int'),
            ], outputDir: tmp.path);

        expect(result.isSuccess, isTrue, reason: result.error);
        expect(
          result.content,
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        );
        expect(result.content, contains('abstract class \$Todo {'));
        expect(result.content, contains(r"@JsonKey(name: 'a\'b')"));
        expect(result.content, contains('String get title;'));
        expect(result.content, contains('int get count;'));
        expect(
          result.content.indexOf('String get title;'),
          lessThan(result.content.indexOf('int get count;')),
        );
        expect(parseString(content: result.content).errors, isEmpty);
      },
    );
  });
}
