part of '../zorphy_mcp_server.dart';

Future<String> _createEntity(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final archetype = ZorphyArchetype.values.byName(
    arguments['archetype'] as String,
  );
  final outputDir = arguments['outputDir'] as String?;
  final fields = fieldDefinitions(arguments['fields']);
  final variants = variantDefinitions(arguments['variants']);
  final dryRun = arguments['dryRun'] as bool? ?? false;
  final result = await EntityCreator(baseOutputDir: outputDir).create(
    EntityConfig(
      name: name,
      outputDir: outputDir,
      archetype: archetype,
      principalKey: arguments['principalKey'] as String? ?? 'id',
      replaySafe: arguments['replaySafe'] as bool?,
      fields: fields,
      variants: variants,
      extendsInterface: arguments['extends'] as String?,
      dryRun: dryRun,
    ),
  );
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  // A dry run returns the proposed path without writing the file — label it as
  // a preview so a client does not proceed as if the file exists.
  final verb = dryRun ? 'Would create' : 'Created';
  return '$verb ${archetype.name}: ${result.className}\n'
      'Path: ${result.filePath}\n'
      'Fields: ${result.fields.length}';
}

Future<String> _createEnum(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final values = (arguments['values'] as List).cast<String>();
  final outputDir = arguments['outputDir'] as String?;
  final result = await EntityCreator(baseOutputDir: outputDir)
      .createEnum(EnumConfig(name: name, outputDir: outputDir, values: values));
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created enum: ${result.enumName}\nPath: ${result.filePath}';
}

Future<String> _addField(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final fields = fieldDefinitions(arguments['fields']);
  final outputDir = arguments['outputDir'] as String?;
  final result = await EntityCreator(baseOutputDir: outputDir)
      .addFields(name, fields, outputDir: outputDir);
  if (!result.isSuccess) {
    final reason = result.error ?? 'Unknown Zorphy creation error';
    throw StateError('$reason (entity: $name)');
  }
  return 'Added ${fields.length} field(s) to ${result.className}';
}

Future<String> _listEntities(Map<String, dynamic> arguments) async {
  final directory = Directory(
    arguments['directory'] as String? ?? 'lib/src/domain/entities',
  );
  if (!await directory.exists()) return 'No Zorphy v3 declarations found.';

  const archetypes = {
    'ZorphyEntity',
    'ZorphyValue',
    'ZorphyUnion',
    'ZorphyState',
    'ZorphyIntent',
  };
  final declarations = <String>[];
  await for (final entity in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is! File ||
        !entity.path.endsWith('.dart') ||
        entity.path.endsWith('.g.dart') ||
        entity.path.endsWith('.zorphy.dart') ||
        entity.path.endsWith('.freezed.dart')) {
      continue;
    }
    final parsed = parseString(
      content: await entity.readAsString(),
      throwIfDiagnostics: false,
    );
    for (final declaration in parsed.unit.declarations) {
      if (declaration is EnumDeclaration) {
        declarations.add('${declaration.namePart.typeName.lexeme} — enum');
        continue;
      }
      if (declaration is! ClassDeclaration) continue;
      for (final annotation in declaration.metadata) {
        if (archetypes.contains(annotation.name.name)) {
          final name = declaration.namePart.typeName.lexeme.replaceAll(
            r'$',
            '',
          );
          declarations.add('$name — ${annotation.toSource()}');
        }
      }
    }
  }
  declarations.sort();
  return declarations.isEmpty
      ? 'No Zorphy v3 declarations found.'
      : 'Zorphy v3 declarations:\n${declarations.join('\n')}';
}

Future<String> _migrateV3(Map<String, dynamic> arguments) async {
  final path = arguments['path'] as String;
  final apply = arguments['apply'] as bool? ?? false;
  final result = await const MigrateV3Runner().run(target: path, apply: apply);
  if (result.exitCode != 0) {
    throw StateError('migrate_v3 exited ${result.exitCode}:\n${result.output}');
  }
  return result.output.isEmpty ? 'migrate_v3 completed.' : result.output;
}

/// Split a comma-separated field list on depth-0 commas only, so a generic
/// type argument (`Map<String, int>`) stays intact. Mirrors the CLI
/// `_CreateCommand._parseFields` so `V:a:String,b:Int` yields two fields here
/// exactly as it does on the CLI (string-variant asymmetry finding).
