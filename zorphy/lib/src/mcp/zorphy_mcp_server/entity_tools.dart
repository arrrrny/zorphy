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
  }
  return fieldDefinitions(raw);
}

/// Decodes an optional `variants` argument: strings or objects, nothing else.
List<UnionVariantDefinition> _variantDefinitions(
  Map<String, Object?> arguments,
) {
  final List<Object?>? raw = _optionalList(arguments, 'variants');
  if (raw == null) return const [];
  for (final variant in raw) {
    if (variant is! String && variant is! Map<String, Object?>) {
      throw _InvalidParams(
        'Invalid params: "variants" must be an array of strings or objects',
      );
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

/// The canonical workspace root every filesystem tool argument is confined
/// to: the directory the MCP server was started in (the client's project).
String get _workspaceRoot => Directory.current.path;

/// Canonical absolute path for a filesystem tool argument, confined to the
/// MCP workspace root ([workspaceRoot], defaulting to the server's working
/// directory).
///
/// Both escapes are refused: the lexical one (`../outside`, an absolute path
/// elsewhere) and the symlink one (an entry inside the workspace pointing
/// outside, including a not-yet-existing file under such a parent). The
/// returned path is canonical, so a later symlink swap cannot redirect the
/// write. A violation throws [ArgumentError], which the tool dispatcher
/// reports as a clean MCP tool error.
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
  if (lexical != root && !p.isWithin(root, lexical)) {
    throw ArgumentError('"$argument" is outside the workspace root: $value');
  }
  final String resolved = _canonicalPath(lexical);
  if (resolved != root && !p.isWithin(root, resolved)) {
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
  final String? outputDir = _optionalPath(arguments, 'outputDir');
  final fields = _fieldDefinitions(arguments, 'fields');
  final variants = _variantDefinitions(arguments);
  final bool dryRun = _optionalBool(arguments, 'dryRun') ?? false;
  final result = await EntityCreator(baseOutputDir: outputDir).create(
    EntityConfig(
      name: name,
      outputDir: outputDir,
      archetype: archetype,
      principalKey: _optionalString(arguments, 'principalKey') ?? 'id',
      replaySafe: _optionalBool(arguments, 'replaySafe'),
      fields: fields,
      variants: variants,
      extendsInterface: _optionalString(arguments, 'extends'),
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

Future<String> _createEnum(Map<String, Object?> arguments) async {
  final String name = _requireString(arguments, 'name');
  final List<String> values = _requireStrings(arguments, 'values');
  final String? outputDir = _optionalPath(arguments, 'outputDir');
  final result = await EntityCreator(baseOutputDir: outputDir)
      .createEnum(EnumConfig(name: name, outputDir: outputDir, values: values));
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created enum: ${result.enumName}\nPath: ${result.filePath}';
}

Future<String> _addField(Map<String, Object?> arguments) async {
  final String name = _requireString(arguments, 'name');
  final fields = _fieldDefinitions(arguments, 'fields', required: true);
  final String? outputDir = _optionalPath(arguments, 'outputDir');
  final result = await EntityCreator(baseOutputDir: outputDir)
      .addFields(name, fields, outputDir: outputDir);
  if (!result.isSuccess) {
    final reason = result.error ?? 'Unknown Zorphy creation error';
    throw StateError('$reason (entity: $name)');
  }
  return 'Added ${fields.length} field(s) to ${result.className}';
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
