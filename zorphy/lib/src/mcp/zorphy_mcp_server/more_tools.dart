part of '../zorphy_mcp_server.dart';

Future<String> _newEntity(Map<String, Object?> arguments) async {
  final String name = _requireString(arguments, 'name');
  final String outputDir = _confinedOutputDir(arguments);
  final fields = _fieldDefinitions(arguments, 'fields');
  // `new` is the quick path: no fields given means a single identity field, so
  // the scaffold is a usable entity rather than an empty one.
  final effective = fields.isEmpty
      ? fieldDefinitions(const <Map<String, dynamic>>[
          {'name': 'id', 'type': 'String'},
        ])
      : fields;
  final config = EntityConfig(
    name: name,
    outputDir: outputDir,
    archetype: ZorphyArchetype.entity,
    principalKey: 'id',
    fields: effective,
  );
  _confineDerivedTargets(p.join(outputDir, config.snakeName), config.snakeName);
  final result = await EntityCreator(baseOutputDir: outputDir).create(config);
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created ${result.className}\n'
      'Path: ${result.filePath}\n'
      'Fields: ${result.fields.length}';
}

Future<String> _createEntityFromJson(Map<String, Object?> arguments) async {
  final path = confineWorkspacePath(
    _requireString(arguments, 'path'),
    argument: 'path',
  );
  final file = File(path);
  if (!file.existsSync()) {
    throw StateError('JSON file not found: $path');
  }
  final decoded = jsonDecode(file.readAsStringSync());

  // Descriptor mode (backward-compatible): the JSON is an entity descriptor
  // ({name, archetype, fields}) and is passed through unchanged — this keeps
  // existing callers working. A sample is clearly distinguished by the
  // absence of a `fields` array.
  if (decoded is Map<String, Object?> && decoded['fields'] is List) {
    return _createEntity(<String, Object?>{'archetype': 'entity', ...decoded});
  }

  // Sample mode: the JSON is a sample instance. Infer the schema through the
  // shared engine and generate the entity — identical to the CLI's from-json.
  // `prefixNested` mirrors the CLI's --prefix-nested (default on): when false,
  // nested entities get bare names instead of the cumulative parent prefix.
  final prefixNested = arguments['prefixNested'] is bool
      ? arguments['prefixNested'] as bool
      : true;
  final result = await FromJsonPipeline.generate(
    sample: decoded,
    name: p.basenameWithoutExtension(path),
    outputDir: _confinedOutputDir(arguments),
    prefixNested: prefixNested,
    generateFilter: false,
    dryRun: false,
    confineDerived: (dir, file) {
      confineWorkspacePath(dir, argument: 'outputDir');
      confineWorkspacePath(file, argument: 'outputDir');
    },
  );
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Failed to create entity');
  }
  return 'Created entity: ${result.className}\n'
      'Path: ${result.filePath}\n'
      'Fields: ${result.fieldCount}';
}

/// Hard ceiling on a `build_runner` run before the child is killed.
const Duration _buildTimeout = Duration(minutes: 10);

/// Grace period for the output drains once the child has exited or been
/// killed. A descendant that inherited the pipes can outlive the child and
/// hold them open; past this grace the tail is truncated, never a hang.
const Duration _drainGrace = Duration(seconds: 5);

/// Runs [executable] with [args] and captures stdout + stderr in arrival
/// order.
///
/// The exit code can arrive before the last buffered output chunks, so both
/// stream drains are awaited before returning: the tail a caller reports is
/// never truncated. When [timeout] elapses the child is killed and a
/// [StateError] names the command, so a hung build can never hold the MCP
/// request open forever.
@visibleForTesting
Future<({int exitCode, String output})> runProcessCapturingOutput(
  String executable,
  List<String> args, {
  required Duration timeout,
  String? workingDirectory,
}) async {
  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
  );
  final output = <String>[];
  final stdoutDone = process.stdout.transform(utf8.decoder).forEach(output.add);
  final stderrDone = process.stderr.transform(utf8.decoder).forEach(output.add);

  // The exit code can arrive before the last buffered chunks, so both drains
  // are awaited before returning. They are bounded by their own grace: a
  // descendant that inherited the pipes can outlive the child, and a drain
  // that misses the grace is truncated output, never a hang past the ceiling.
  Future<void> drainStreams() async {
    try {
      await Future.wait([stdoutDone, stderrDone]).timeout(_drainGrace);
    } on TimeoutException {
      // Truncated: a pipe holder outlived the child.
    }
  }

  final int exitCode;
  try {
    exitCode = await process.exitCode.timeout(timeout);
  } on TimeoutException {
    process.kill(ProcessSignal.sigkill);
    await process.exitCode;
    await drainStreams();
    throw StateError(
      '$executable ${args.join(' ')} did not finish within '
      '${timeout.inSeconds}s and was killed',
    );
  }
  await drainStreams();
  return (exitCode: exitCode, output: output.join());
}

Future<String> _build(Map<String, Object?> arguments) async {
  final result = await runProcessCapturingOutput(
    'dart',
    [
      'run',
      'build_runner',
      'build',
      // The child must run in the workspace it builds, never in whatever
      // directory the process happens to be in: a client (or a test) selects
      // the workspace without a process-wide `chdir`.
    ],
    timeout: _buildTimeout,
    workingDirectory: _workspaceRoot,
  );
  // On a failed build the actionable diagnostic (the failing builder, the
  // error) is at the END of build_runner's output, so keep the LAST lines.
  final lines = result.output
      .trim()
      .split('\n')
      .where((line) => line.isNotEmpty)
      .toList();
  final tail = (lines.length > 5 ? lines.sublist(lines.length - 5) : lines)
      .join('\n');
  if (result.exitCode != 0) {
    throw StateError('build_runner exited ${result.exitCode}:\n$tail');
  }
  return 'Build succeeded.\n$tail';
}

Future<String> _validate(Map<String, Object?> arguments) async {
  final directory =
      _optionalPath(arguments, 'directory') ??
      confineWorkspacePath(_workspaceRoot, argument: 'directory');
  // The root check alone does not confine what the scan reads: a `lib` entry
  // linked outside is followed by existsSync/listSync before any descendant
  // check runs.
  confineWorkspacePath(p.join(directory, 'lib'), argument: 'directory');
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

Future<String> _doctor(Map<String, Object?> arguments) async {
  final directory =
      _optionalPath(arguments, 'directory') ??
      confineWorkspacePath(_workspaceRoot, argument: 'directory');
  final result = await DoctorService(
    projectDir: directory,
    sourceDirs: const ['lib'],
    log: stderr.writeln,
  ).run(dryRun: true);
  return 'Project: ${result.projectDir}\n'
      // The SDK version alone: `Platform.version` also carries the host OS,
      // architecture and build date, which do not belong in a tool response.
      'Dart: ${Platform.version.split(' ').first}\n'
      'Health: ${result.health.name}\n'
      'Deleted (dry run): ${result.deletedFiles.length}\n'
      'Regenerated: ${result.regeneratedCount}';
}

Future<String> _listEntities(Map<String, Object?> arguments) async {
  final directory = Directory(
    confineWorkspacePath(
      _optionalString(arguments, 'directory') ?? 'lib/src/domain/entities',
      argument: 'directory',
    ),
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

Future<String> _migrateV3(Map<String, Object?> arguments) async {
  final String path = confineWorkspacePath(
    _requireString(arguments, 'path'),
    argument: 'path',
  );
  final bool apply = _optionalBool(arguments, 'apply') ?? false;
  final result = await const MigrateV3Runner().run(target: path, apply: apply);
  if (result.exitCode != 0) {
    throw StateError('migrate_v3 exited ${result.exitCode}:\n${result.output}');
  }
  return result.output.isEmpty ? 'migrate_v3 completed.' : result.output;
}
