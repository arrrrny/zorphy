/// Literal, default-method and argument helpers.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

/// A single-quoted Dart string literal for [value].
///
/// A field name may contain `$` (a legal identifier character, zorphy#534);
/// escaped here so every wire key and pointer this emitter writes — field
/// read (`raw['<name>']`), map write, set membership — stays one literal
/// rather than an interpolation.
String _literal(String value) =>
    "'${value.replaceAll('\\', '\\\\').replaceAll("'", "\\'").replaceAll(r'$', r'\$')}'";

/// A Dart set literal `<String>{...}` of [values] as quoted strings, for the
/// strict-mode declared-field membership test (issue #384).
String _literalSet(Iterable<String> values) =>
    '<String>{${values.map(_literal).join(', ')}}';

String _local(BoundaryField field) => '_${field.name}';

/// The helper name per defaulted field of [own], unique among the class's
/// generated names and never spelled inside a default expression (a
/// self-reference would not resolve).
Map<String, String> _defaultMethodNames(List<BoundaryField> own) {
  final taken = <String>{for (final field in own) field.name};
  final names = <String, String>{};
  for (final field in own) {
    final defaultValue = field.defaultValue;
    if (defaultValue == null) continue;
    var name = '_zorphyDefault_${field.name}';
    while (taken.contains(name) || _mentionsName(defaultValue, name)) {
      name = '${name}_';
    }
    taken.add(name);
    names[field.name] = name;
  }
  return names;
}

/// Whether [source] spells [name] as one identifier token.
bool _mentionsName(String source, String name) =>
    RegExp('(^|[^A-Za-z0-9_\$])${RegExp.escape(name)}([^A-Za-z0-9_\$]|\$)')
        .hasMatch(source);

/// The bare names of [typeParameters] (`T extends num` -> `T`), in order.
List<String> _bareNames(List<String> typeParameters) => [
  for (final parameter in typeParameters)
    parameter.split(' extends ').first.trim(),
];

/// The [TypeReference] re-declaring one type parameter on a static method,
/// carrying its bound (`T extends num`) so the re-declaration satisfies the
/// class's own bound.
TypeReference _genericParameterSpec(String parameter) {
  final separator = parameter.indexOf(' extends ');
  if (separator == -1) {
    return TypeReference((t) => t..symbol = parameter.trim());
  }
  final name = parameter.substring(0, separator).trim();
  final bound = parameter.substring(separator + ' extends '.length).trim();
  return TypeReference((t) {
    t.symbol = name;
    t.bound = referType(bound);
  });
}

/// The parameterized type a generic node's boundary result carries
/// (`CreateParams<T, U>`), or the bare [node] name for a non-generic one.
String _resultType(ZorphyNodeIr node, Iterable<String> typeParams) =>
    typeParams.isEmpty
    ? node.cleanName
    : '${node.cleanName}<${typeParams.join(', ')}>';

/// The `toWire` encoder parameter name for type parameter [parameter].
String _encoderName(String parameter) => 'encode$parameter';

/// The type-parameter names a node's `toWire` ENCODER parameters are named
/// after, one per entry of `node.typeParameters`.
///
/// `toWire` overrides the parent's `toWire`, and Dart requires an overriding
/// method's NAMED optional parameters to keep the overridden method's names.
/// A node may RENAME an inherited type parameter — `$Envelope<T>` with a
/// `$Closed<U>` variant — so naming the encoder after the node's LOCAL
/// spelling (`encodeU`) makes the override invalid:
///
///     'Closed.toWire' (... Function(U ...)? encodeU ...) isn't a valid
///     override of 'Envelope.toWire' (... Function(U ...)? encodeT ...)
///
/// The name is therefore anchored at the hierarchy ROOT's declaration, which
/// is also what `PolymorphicClassEmitter._superTypeName` reads for the
/// `extends` clause (`Closed<U> extends Envelope<U>` — the bindings are
/// positional), while the parameter's TYPE keeps the node's own spelling. A
/// parameter the root does not declare (a node adding its own) keeps its
/// local name: an overriding method MAY add optional named parameters.
List<String> _encoderAnchoredNames(ZorphyNodeIr node) {
  final own = _bareNames(node.typeParameters);
  final root = node.superTypes.isEmpty ? node : node.superTypes.last;
  final anchored = _bareNames(root.typeParameters);
  return [
    for (var i = 0; i < own.length; i++)
      i < anchored.length ? anchored[i] : own[i],
  ];
}

/// The `fromWire` decoder parameter name for type parameter [parameter].
String _decoderName(String parameter) => 'decode$parameter';

/// `$`/`$$` are generator declaration prefixes, never Dart identifiers.
String _strip(String type) => type.trim().replaceAll(r'$', '');

/// Splits `A, B<C, D>` into `['A', 'B<C, D>']` on top-level commas.
List<String> _splitArguments(String input) {
  final out = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (char == '<' || char == '(' || char == '[') depth++;
    if (char == '>' || char == ')' || char == ']') depth--;
    if (char == ',' && depth == 0) {
      out.add(input.substring(start, i));
      start = i + 1;
    }
  }
  if (start < input.length) out.add(input.substring(start));
  return out;
}

// ── Helper specs ─────────────────────────────────────────────────

Method _describeHelper() => Method((m) {
  m
    ..name = '_boundaryDescribe'
    ..returns = refer('String')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..body = Code('''
if (value == null) return 'null';
final text = value.toString();
final clipped = text.length > 60 ? '\${text.substring(0, 60)}…' : text;
return '\${value.runtimeType} ("\$clipped")';''');
});

Method _prefixHelper() => Method((m) {
  m
    ..name = '_boundaryPrefix'
    ..returns = refer('List<FieldViolation>')
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..requiredParameters.add(_param('path', 'String'))
    ..body = Code('''
return violations
  .map(
    (violation) => FieldViolation(
      path: path + violation.path,
      expected: violation.expected,
      actual: violation.actual,
      code: violation.code,
    ),
  )
  .toList();''');
});

Method _asHelper() => Method((m) {
  m
    ..name = '_boundaryAs'
    ..types.add(refer('T'))
    ..returns = refer('T?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..body = Code('''
if (value is T) return value;
violations.add(
FieldViolation(
  path: path,
  expected: '\$T',
  actual: _boundaryDescribe(value),
),
);
return null;''');
});

Method _objectHelper() => Method((m) {
  m
    ..name = '_boundaryObject'
    ..returns = refer('Map<String, Object?>?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    // Only a genuine `Map<String, Object?>` is accepted. A map with non-String
    // keys (`{1: 'a'}`) is NOT coerced via `'$key'` — that silently invents
    // string keys and hides corruption — it becomes a `FieldViolation`, the
    // same way `_boundaryAs` reports a scalar type mismatch.
    ..body = Code('''
if (value is Map<String, Object?>) return value;
violations.add(
FieldViolation(
  path: path,
  expected: 'Map<String, Object?>',
  actual: _boundaryDescribe(value),
),
);
return null;''');
});

Method _listHelper() => Method((m) {
  m
    ..name = '_boundaryList'
    ..returns = refer('List<Object?>?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..body = Code('''
if (value is List<Object?>) return value;
if (value is List) return List<Object?>.of(value);
violations.add(
FieldViolation(
  path: path,
  expected: 'List<Object?>',
  actual: _boundaryDescribe(value),
),
);
return null;''');
});

/// Adds one decoded element to a `Set`, making a duplicate a NAMED violation
/// under strict mode (issue #1024) instead of a silent cardinality loss.
///
/// `Set.add` returns `false` exactly when the value was already present, so
/// the check needs no second lookup. Tolerant mode keeps the dedup
/// semantics the wire always had: the duplicate is dropped, not an error.
Method _setAddHelper() => Method((m) {
  m
    ..name = '_boundarySetAdd'
    ..types.add(refer('T'))
    ..returns = refer('void')
    ..requiredParameters.addAll([
      _param('target', 'Set<T>'),
      _param('value', 'T'),
      _param('path', 'String'),
      _param('violations', 'List<FieldViolation>'),
      _param('strict', 'bool'),
    ])
    ..body = Code('''
if (target.add(value)) return;
if (!strict) return;
violations.add(
FieldViolation(
  path: path,
  expected: 'unique Set<T> element',
  actual: _boundaryDescribe(value),
  code: 'duplicateElement',
),
);''');
});

Method _doubleHelper() => Method((m) {
  m
    ..name = '_boundaryDouble'
    ..returns = refer('double?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    // A JSON payload spells 1.0 as `1`, so an `int` IS a legal double.
    ..body = Code('''
if (value is double) return value;
if (value is num) return value.toDouble();
violations.add(
FieldViolation(
  path: path,
  expected: 'double',
  actual: _boundaryDescribe(value),
),
);
return null;''');
});

Method _dateTimeHelper() => Method((m) {
  m
    ..name = '_boundaryDateTime'
    ..returns = refer('DateTime?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..body = Code('''
if (value is DateTime) return value;
if (value is String) {
final parsed = DateTime.tryParse(value);
if (parsed != null) return parsed;
}
violations.add(
FieldViolation(
  path: path,
  expected: 'DateTime (ISO-8601 String)',
  actual: _boundaryDescribe(value),
),
);
return null;''');
});

Method _uriHelper() => Method((m) {
  m
    ..name = '_boundaryUri'
    ..returns = refer('Uri?')
    ..requiredParameters.addAll([
      _param('value', 'Object?'),
      _param('path', 'String'),
      _param('violations', 'List<FieldViolation>'),
    ])
    ..body = Code('''
if (value is Uri) return value;
if (value is String) {
final parsed = Uri.tryParse(value);
if (parsed != null) return parsed;
}
violations.add(
FieldViolation(
  path: path,
  expected: 'Uri (String)',
  actual: _boundaryDescribe(value),
),
);
return null;''');
});

/// A map read that keeps the key's in-memory type: a `Map<int, V>` handed to
/// the codec directly is a `Map<Object?, Object?>`, while a JSON transport
/// always delivers a `Map<String, Object?>` whose keys the caller parses back.
Method _entriesHelper() => Method((m) {
  m
    ..name = '_boundaryEntries'
    ..returns = refer('Map<Object?, Object?>?')
    ..requiredParameters.addAll([
      _param('value', 'Object?'),
      _param('path', 'String'),
      _param('violations', 'List<FieldViolation>'),
    ])
    ..body = Code('''
if (value is Map<String, Object?>) return value;
if (value is Map) return Map<Object?, Object?>.of(value);
violations.add(
FieldViolation(
  path: path,
  expected: 'Map<Object?, Object?>',
  actual: _boundaryDescribe(value),
),
);
return null;''');
});

Parameter _param(String name, String type) => Parameter((p) {
  p
    ..name = name
    ..type = referType(type);
});

extension _BoundaryPrivateHelpers on BoundaryCodecEmitter {
  /// The zero-argument static that evaluates each declared default of [own].
  ///
  /// Splitting the default out of `fromWire`'s body is what makes it
  /// collision-free: a static method has no decoder parameters and no decode
  /// locals, so an identifier in the default resolves exactly as the spec's
  /// library resolved it (review finding on #1022). The method is generic
  /// exactly over the field type's type parameters, so a `List<T>` default
  /// keeps its element type without a static referencing the class's `T`.
  List<Method> _defaultMethods(ZorphyNodeIr node, List<BoundaryField> own) {
    if (!node.isConcreteLeaf) return const [];
    final typeParams = node.typeParameters.isNotEmpty
        ? _bareNames(node.typeParameters)
        : const <String>[];
    final names = _defaultMethodNames(own);
    return [
      for (final field in own)
        if (field.defaultValue != null)
          Method((m) {
            m
              ..name = names[field.name]!
              ..static = true
              ..returns = referType(
                field.isNullable ? '${field.baseType}?' : field.baseType,
              )
              ..body = Code('return ${field.defaultValue};');
            for (final parameter in typeParams) {
              if (_mentionsName(field.baseType, parameter)) {
                m.types.add(refer(parameter));
              }
            }
          }),
    ];
  }
}
