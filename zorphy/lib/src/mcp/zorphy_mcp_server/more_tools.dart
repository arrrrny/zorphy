part of '../zorphy_mcp_server.dart';

Future<String> _newEntity(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final outputDir = arguments['outputDir'] as String?;
  final fields = fieldDefinitions(
    (arguments['fields'] as List?)?.cast<Map<String, dynamic>>() ??
        const <Map<String, dynamic>>[],
  );
  // `new` is the quick path: no fields given means a single identity field, so
  // the scaffold is a usable entity rather than an empty one.
  final effective = fields.isEmpty
      ? fieldDefinitions(const <Map<String, dynamic>>[
          {'name': 'id', 'type': 'String'},
        ])
      : fields;
  final result = await EntityCreator(baseOutputDir: outputDir).create(
    EntityConfig(
      name: name,
      outputDir: outputDir,
      archetype: ZorphyArchetype.entity,
      principalKey: 'id',
      fields: effective,
    ),
  );
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created ${result.className}\n'
      'Path: ${result.filePath}\n'
      'Fields: ${result.fields.length}';
}

Future<String> _createEntityFromJson(Map<String, dynamic> arguments) async {
  final path = arguments['path'] as String;
  final file = File(path);
  if (!file.existsSync()) {
    throw StateError('JSON file not found: $path');
  }
  final decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    throw StateError('Expected a JSON object in $path');
  }
  // The tool schema requires only `path`, so a description without
  // `archetype` is valid input — default it to `entity` (mirroring
  // `new_entity`) instead of surfacing a raw `Null is not a subtype of
  // String` cast error from `_createEntity`.
  final entityArguments = <String, dynamic>{'archetype': 'entity', ...decoded};
  return _createEntity(entityArguments);
}

Future<String> _build(Map<String, dynamic> arguments) async {
  final process = await Process.start('dart', ['run', 'build_runner', 'build']);
  final output = <String>[];
  process.stdout.transform(utf8.decoder).forEach(output.add);
  process.stderr.transform(utf8.decoder).forEach(output.add);
  final exitCode = await process.exitCode;
  // On a failed build the actionable diagnostic (the failing builder, the
  // error) is at the END of build_runner's output, so keep the LAST lines.
  final lines = output
      .join('')
      .trim()
      .split('\n')
      .where((line) => line.isNotEmpty)
      .toList();
  final tail = (lines.length > 5 ? lines.sublist(lines.length - 5) : lines)
      .join('\n');
  if (exitCode != 0) {
    throw StateError('build_runner exited $exitCode:\n$tail');
  }
  return 'Build succeeded.\n$tail';
}

Future<String> _validate(Map<String, dynamic> arguments) async {
  final directory = arguments['directory'] as String? ?? Directory.current.path;
  final result = ProjectValidator(
    projectDir: directory,
    sourceDirs: const ['lib'],
  ).validate();
  if (!result.hasIssues) {
    return 'No problems found (${result.filesScanned} files scanned).';
  }
  final lines = <String>[
    '${result.findings.length} problem(s) in ${result.validatedDir}:',
  ];
  for (final finding in result.findings) {
    final where = finding.filePath == null ? '' : ' (${finding.filePath})';
    lines.add('- [${finding.severity.name}] ${finding.message}$where');
  }
  return lines.join('\n');
}

Future<String> _doctor(Map<String, dynamic> arguments) async {
  final directory = arguments['directory'] as String? ?? Directory.current.path;
  final result = await DoctorService(
    projectDir: directory,
    sourceDirs: const ['lib'],
  ).run(dryRun: true);
  return 'Project: ${result.projectDir}\n'
      'Dart: ${Platform.version}\n'
      'Health: ${result.health.name}\n'
      'Deleted (dry run): ${result.deletedFiles.length}\n'
      'Regenerated: ${result.regeneratedCount}';
}
