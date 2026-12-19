part of '../zorphy_mcp_server.dart';

/// An invalid tool argument: answered as JSON-RPC `-32602` (Invalid params),
/// because the request never reached the tool's own error surface.
class _InvalidParams implements Exception {
  const _InvalidParams(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads a required non-empty string argument.
String _requireString(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value is String && value.isNotEmpty) return value;
  throw _InvalidParams('Invalid params: "$name" must be a non-empty string');
}

/// Reads an optional string argument (`null` when absent).
String? _optionalString(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value == null) return null;
  if (value is String) return value;
  throw _InvalidParams('Invalid params: "$name" must be a string');
}

/// Reads an optional boolean argument (`null` when absent).
bool? _optionalBool(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value == null) return null;
  if (value is bool) return value;
  throw _InvalidParams('Invalid params: "$name" must be a boolean');
}

/// Reads an optional array argument (`null` when absent).
List<Object?>? _optionalList(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value == null) return null;
  if (value is List) return value;
  throw _InvalidParams('Invalid params: "$name" must be an array');
}

/// Reads a required array-of-strings argument.
List<String> _requireStrings(Map<String, Object?> arguments, String name) {
  final List<Object?>? values = _optionalList(arguments, name);
  if (values == null) {
    throw _InvalidParams('Invalid params: "$name" is required');
  }
  final result = <String>[];
  for (final value in values) {
    if (value is! String) {
      throw _InvalidParams(
        'Invalid params: "$name" must be an array of strings',
      );
    }
    result.add(value);
  }
  return result;
}

/// Validates the members [decodeField] casts blindly, so a malformed object
/// field is `-32602` (invalid params) instead of a raw cast error surfaced as
/// a tool-result failure.
void _validateFieldMembers(
  Map<String, Object?> field, {
  required String argument,
}) {
  if (field['name'] is! String) {
    throw _InvalidParams(
      'Invalid params: "$argument" entries need a string "name"',
    );
  }
  if (field['type'] is! String) {
    throw _InvalidParams(
      'Invalid params: "$argument" entries need a string "type"',
    );
  }
}

/// Decodes an optional array-of-objects `fields` argument (validated here so
/// the decoder never sees a shape it would cast blindly).
List<FieldDefinition> _fieldDefinitions(
  Map<String, Object?> arguments,
  String name, {
  bool required = false,
}) {
  final List<Object?>? raw = _optionalList(arguments, name);
  if (raw == null) {
    if (required) throw _InvalidParams('Invalid params: "$name" is required');
    return const [];
  }
  for (final field in raw) {
    if (field is! Map<String, Object?>) {
      throw _InvalidParams(
        'Invalid params: "$name" must be an array of objects',
      );
    }
    _validateFieldMembers(field, argument: name);
  }
  return fieldDefinitions(raw);
}

/// Decodes an optional `variants` argument: strings or objects, nothing else.
///
/// Object variants are validated recursively before the decoder casts their
/// `name` and hands `fields` back to [fieldDefinitions].
List<UnionVariantDefinition> _variantDefinitions(
  Map<String, Object?> arguments,
) {
  final List<Object?>? raw = _optionalList(arguments, 'variants');
  if (raw == null) return const [];
  for (final variant in raw) {
    if (variant is String) continue;
    if (variant is! Map<String, Object?>) {
      throw _InvalidParams(
        'Invalid params: "variants" must be an array of strings or objects',
      );
    }
    if (variant['name'] is! String) {
      throw _InvalidParams(
        'Invalid params: "variants" entries need a string "name"',
      );
    }
    final Object? fields = variant['fields'];
    if (fields == null) continue;
    if (fields is! List) {
      throw _InvalidParams(
        'Invalid params: "variants" "fields" must be an array',
      );
    }
    for (final field in fields) {
      if (field is! Map<String, Object?>) {
        throw _InvalidParams(
          'Invalid params: "variants" "fields" must be an array of objects',
        );
      }
      _validateFieldMembers(field, argument: 'variants[].fields');
    }
  }
  return variantDefinitions(raw);
}

/// Reads an optional filesystem path argument, confined to the workspace.
String? _optionalPath(Map<String, Object?> arguments, String name) {
  final String? value = _optionalString(arguments, name);
  if (value == null) return null;
  return confineWorkspacePath(value, argument: name);
}

/// The CLI's default output directory, resolved and confined like an explicit
/// one: with `outputDir` omitted, `EntityCreator` would otherwise write to
/// this path unchecked, so a workspace `lib` symlinked outside would redirect
/// every default write.
const String _defaultOutputDir = 'lib/src/domain/entities';

/// The confined output directory: the explicit argument when present, the
/// confined default otherwise.
String _confinedOutputDir(Map<String, Object?> arguments) =>
    _optionalPath(arguments, 'outputDir') ??
    confineWorkspacePath(_defaultOutputDir, argument: 'outputDir');

/// The canonical workspace root every filesystem tool argument is confined
/// to: the directory the MCP server was started in (the client's project).
String get _workspaceRoot => Directory.current.path;

/// Canonical absolute path for a filesystem tool argument, confined to the
/// MCP workspace root ([workspaceRoot], defaulting to the server's working
/// directory).
///
/// Both escapes are refused: the lexical one (`../outside`, an absolute path
/// elsewhere) and the symlink one (an entry inside the workspace pointing
/// outside, including a not-yet-existing file under such a parent). An
/// absolute path that names the workspace through a symlinked alias is
/// accepted: its canonical form is inside even though its lexical form is not.
///
/// The confinement validates the path at THIS moment. The returned path is
/// canonical, but a write still opens it by name: a concurrent process that
/// swaps a directory for an outside-pointing symlink between this check and
/// the write is not detected. A violation throws [ArgumentError], which the
/// tool dispatcher reports as a clean MCP tool error.
@visibleForTesting
String confineWorkspacePath(
  Object? value, {
  required String argument,
  String? workspaceRoot,
}) {
  if (value is! String || value.isEmpty) {
    throw _InvalidParams(
      'Invalid params: "$argument" must be a non-empty string',
    );
  }
  final String root = _canonicalPath(workspaceRoot ?? _workspaceRoot);
  final String lexical = p.normalize(
    p.isAbsolute(value) ? value : p.join(root, value),
  );
  final String resolved = _canonicalPath(lexical);
  final bool lexicalInside = lexical == root || p.isWithin(root, lexical);
  final bool resolvedInside = resolved == root || p.isWithin(root, resolved);
  if (!lexicalInside && !resolvedInside) {
    throw ArgumentError('"$argument" is outside the workspace root: $value');
  }
  if (!resolvedInside) {
    throw ArgumentError(
      '"$argument" resolves outside the workspace root through a symlink: '
      '$value',
    );
  }
  return resolved;
}

/// Resolves [path] to a canonical absolute path even when the leaf does not
/// exist yet: the nearest existing ancestor is resolved (symlinks and all) and
/// the missing tail is appended to it.
///
/// A dangling symlink is followed by its written target, not treated as a
/// missing name: once that target is created, a write through the link would
/// escape. [seenLinks] breaks a link cycle.
String _canonicalPath(String path, [Set<String>? seenLinks]) {
  final pending = <String>[];
  var current = p.normalize(path);
  while (true) {
    try {
      final String resolved = _resolveExisting(current);
      return p.normalize(p.joinAll([resolved, ...pending.reversed]));
    } on FileSystemException {
      final String parent = p.dirname(current);
      if (parent == current) return p.normalize(path);
      if (FileSystemEntity.typeSync(current, followLinks: false) ==
          FileSystemEntityType.link) {
        final links = seenLinks ?? <String>{};
        if (!links.add(current)) return p.normalize(path);
        final String target = Link(current).targetSync();
        final String absolute = p.isAbsolute(target)
            ? target
            : p.join(parent, target);
        return _canonicalPath(
          p.joinAll([absolute, ...pending.reversed]),
          links,
        );
      }
      pending.add(p.basename(current));
      current = parent;
    }
  }
}

/// `resolveSymbolicLinksSync` for whichever entity kind [path] actually is.
String _resolveExisting(String path) {
  switch (FileSystemEntity.typeSync(path, followLinks: false)) {
    case FileSystemEntityType.directory:
      return Directory(path).resolveSymbolicLinksSync();
    case FileSystemEntityType.link:
      return Link(path).resolveSymbolicLinksSync();
    default:
      return File(path).resolveSymbolicLinksSync();
  }
}

ZorphyArchetype _archetype(Map<String, Object?> arguments) {
  final String name = _requireString(arguments, 'archetype');
  try {
    return ZorphyArchetype.values.byName(name);
  } on ArgumentError {
    throw _InvalidParams('Invalid params: unknown archetype "$name"');
  }
}

Future<String> _createEntity(Map<String, Object?> arguments) async {
  final String name = _requireString(arguments, 'name');
  final ZorphyArchetype archetype = _archetype(arguments);
  final String outputDir = _confinedOutputDir(arguments);
  final fields = _fieldDefinitions(arguments, 'fields');
  final variants = _variantDefinitions(arguments);
  final bool dryRun = _optionalBool(arguments, 'dryRun') ?? false;
  final config = EntityConfig(
    name: name,
    outputDir: outputDir,
    archetype: archetype,
    principalKey: _optionalString(arguments, 'principalKey') ?? 'id',
    replaySafe: _optionalBool(arguments, 'replaySafe'),
    fields: fields,
    variants: variants,
    extendsInterface: _optionalString(arguments, 'extends'),
    dryRun: dryRun,
  );
  _confineDerivedTargets(p.join(outputDir, config.snakeName), config.snakeName);
  final result = await EntityCreator(baseOutputDir: outputDir).create(config);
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

Future<String> _createEnum(Map<String, Object?> arguments) async {
  final String name = _requireString(arguments, 'name');
  final List<String> values = _requireStrings(arguments, 'values');
  final String outputDir = _confinedOutputDir(arguments);
  final config = EnumConfig(name: name, outputDir: outputDir, values: values);
  final String enumsDir = p.join(outputDir, 'enums');
  _confineDerivedTargets(enumsDir, config.snakeName, extra: 'index.dart');
  final result = await EntityCreator(baseOutputDir: outputDir)
      .createEnum(config);
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created enum: ${result.enumName}\nPath: ${result.filePath}';
}

Future<String> _addField(Map<String, Object?> arguments) async {
  final String name = _requireString(arguments, 'name');
  final fields = _fieldDefinitions(arguments, 'fields', required: true);
  final String outputDir = _confinedOutputDir(arguments);
  final String snakeName = EntityConfig(name: name).snakeName;
  _confineDerivedTargets(p.join(outputDir, snakeName), snakeName);
  final result = await EntityCreator(baseOutputDir: outputDir)
      .addFields(name, fields, outputDir: outputDir);
  if (!result.isSuccess) {
    final reason = result.error ?? 'Unknown Zorphy creation error';
    throw StateError('$reason (entity: $name)');
  }
  return 'Added ${fields.length} field(s) to ${result.className}';
}

/// Confines the paths a creator DERIVES from an already-confined directory:
/// the directory itself, the `<snakeName>.dart` it writes, and any [extra]
/// file (the enum barrel). A directory that is inside but holds an
/// outside-pointing link for one of these names would redirect the write past
/// the `outputDir` check alone.
void _confineDerivedTargets(
  String directory,
  String snakeName, {
  String? extra,
}) {
  confineWorkspacePath(directory, argument: 'outputDir');
  confineWorkspacePath(
    p.join(directory, '$snakeName.dart'),
    argument: 'outputDir',
  );
  if (extra != null) {
    confineWorkspacePath(p.join(directory, extra), argument: 'outputDir');
  }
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
