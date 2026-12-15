part of '../entity_creator.dart';

Future<void> _updateEnumIndexFile(String enumsDir) async {
  final indexFile = File(p.join(enumsDir, 'index.dart'));
  final allEnums = <String>[];

  await for (final entity in Directory(enumsDir).list()) {
    if (entity is File &&
        entity.path.endsWith('.dart') &&
        !entity.path.contains('index.dart')) {
      final enumName = p.basenameWithoutExtension(entity.path);
      allEnums.add(enumName);
    }
  }

  allEnums.sort();

  final specs = <Spec>[
    Code(
      '// Auto-generated enum barrel file\n'
      '// Exports all enums for easy importing\n'
      '// Generated at: ${DateTime.now().toIso8601String()}\n',
    ),
    for (final enumName in allEnums) Directive.export('$enumName.dart'),
  ];
  await indexFile.writeAsString(
    EntityTemplateGenerator.emitLibrary(specs, name: 'enums'),
  );
}
