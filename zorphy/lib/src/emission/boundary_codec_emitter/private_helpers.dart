/// Literal, default-method and argument helpers.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

/// A Dart set literal `<String>{...}` of [values] as quoted strings, for the
/// strict-mode declared-field membership test (issue #384).
String _literalSet(Iterable<String> values) =>
    '<String>{${values.map(dartStringLiteral).join(', ')}}';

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
List<String> _splitArguments(String input) => splitTopLevel(input);

// ── Helper specs ─────────────────────────────────────────────────

/// `if (<condition>) <body>` as a code_builder [Conditional].
Code _if(Expression condition, Code body) => Conditional(
  (c) => c.branches.add(
    Branch(
      (b) => b
        ..condition = Condition.expression(condition)
        ..body = body,
    ),
  ),
);

/// `return;` for a void helper that bails out early.
const Code _bareReturn = Code('return;');

/// The shared `FieldViolation(...)` every boundary helper reports.
///
/// [actual] defaults to the described offending `value`; [code] is omitted
/// unless the violation carries one.
Expression _violation({
  required Expression path,
  required Expression expected,
  Expression? actual,
  Expression? code,
}) => refer('FieldViolation').call([], {
  'path': path,
  'expected': expected,
  'actual': actual ?? refer('_boundaryDescribe').call([refer('value')]),
  if (code != null) 'code': code,
});

Method _describeHelper() => Method((m) {
  m
    ..name = '_boundaryDescribe'
    ..returns = refer('String')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..body = Block.of([
      _if(
        refer('value').equalTo(literalNull),
        literalString('null').returned.statement,
      ),
      declareFinal('text')
          .assign(refer('value').property('toString').call([]))
          .statement,
      declareFinal('clipped')
          .assign(
            refer('text')
                .property('length')
                .greaterThan(literalNum(60))
                .conditional(
                  // A literal `$` is left unescaped by code_builder, so this
                  // renders as an interpolation in the EMITTED source.
                  literalString(r'${text.substring(0, 60)}…'),
                  refer('text'),
                ),
          )
          .statement,
      literalString(r'${value.runtimeType} ("$clipped")').returned.statement,
    ]);
});

Method _prefixHelper() => Method((m) {
  m
    ..name = '_boundaryPrefix'
    ..returns = refer('List<FieldViolation>')
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..requiredParameters.add(_param('path', 'String'))
    ..body = refer('violations')
        .property('map')
        .call([
          Method((closure) {
            closure
              ..requiredParameters.add(Parameter((p) => p..name = 'violation'))
              ..lambda = true
              ..body = refer('FieldViolation').call([], {
                'path': refer('path')
                    .operatorAdd(refer('violation').property('path')),
                'expected': refer('violation').property('expected'),
                'actual': refer('violation').property('actual'),
                'code': refer('violation').property('code'),
              }).code;
          }).closure,
        ])
        .property('toList')
        .call([])
        .returned
        .statement;
});

Method _asHelper() => Method((m) {
  m
    ..name = '_boundaryAs'
    ..types.add(refer('T'))
    ..returns = refer('T?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..body = Block.of([
      _if(
        refer('value').isA(referType('T')),
        refer('value').returned.statement,
      ),
      refer('violations').property('add').call([
        _violation(path: refer('path'), expected: literalString(r'$T')),
      ]).statement,
      literalNull.returned.statement,
    ]);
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
    ..body = Block.of([
      _if(
        refer('value').isA(referType('Map<String, Object?>')),
        refer('value').returned.statement,
      ),
      refer('violations').property('add').call([
        _violation(
          path: refer('path'),
          expected: literalString('Map<String, Object?>'),
        ),
      ]).statement,
      literalNull.returned.statement,
    ]);
});

Method _listHelper() => Method((m) {
  m
    ..name = '_boundaryList'
    ..returns = refer('List<Object?>?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..body = Block.of([
      _if(
        refer('value').isA(referType('List<Object?>')),
        refer('value').returned.statement,
      ),
      _if(
        refer('value').isA(referType('List')),
        refer('List<Object?>')
            .property('of')
            .call([refer('value')])
            .returned
            .statement,
      ),
      refer('violations').property('add').call([
        _violation(
          path: refer('path'),
          expected: literalString('List<Object?>'),
        ),
      ]).statement,
      literalNull.returned.statement,
    ]);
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
    ..body = Block.of([
      _if(refer('target').property('add').call([refer('value')]), _bareReturn),
      _if(refer('strict').negate(), _bareReturn),
      refer('violations').property('add').call([
        _violation(
          path: refer('path'),
          expected: literalString('unique Set<T> element'),
          code: literalString('duplicateElement'),
        ),
      ]).statement,
    ]);
});

Method _doubleHelper() => Method((m) {
  m
    ..name = '_boundaryDouble'
    ..returns = refer('double?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    // A JSON payload spells 1.0 as `1`, so an `int` IS a legal double.
    ..body = Block.of([
      _if(
        refer('value').isA(referType('double')),
        refer('value').returned.statement,
      ),
      _if(
        refer('value').isA(referType('num')),
        refer('value').property('toDouble').call([]).returned.statement,
      ),
      refer('violations').property('add').call([
        _violation(path: refer('path'), expected: literalString('double')),
      ]).statement,
      literalNull.returned.statement,
    ]);
});

Method _dateTimeHelper() => Method((m) {
  m
    ..name = '_boundaryDateTime'
    ..returns = refer('DateTime?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..body = Block.of([
      _if(
        refer('value').isA(referType('DateTime')),
        refer('value').returned.statement,
      ),
      _if(
        refer('value').isA(referType('String')),
        Block.of([
          declareFinal('parsed')
              .assign(
                refer('DateTime').property('tryParse').call([refer('value')]),
              )
              .statement,
          _if(
            refer('parsed').notEqualTo(literalNull),
            refer('parsed').returned.statement,
          ),
        ]),
      ),
      refer('violations').property('add').call([
        _violation(
          path: refer('path'),
          expected: literalString('DateTime (ISO-8601 String)'),
        ),
      ]).statement,
      literalNull.returned.statement,
    ]);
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
