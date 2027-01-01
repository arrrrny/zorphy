part of '../boundary_codec_emitter.dart';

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
  'code': ?code,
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

Method _uriHelper() => Method((m) {
  m
    ..name = '_boundaryUri'
    ..returns = refer('Uri?')
    ..requiredParameters.add(_param('value', 'Object?'))
    ..requiredParameters.add(_param('path', 'String'))
    ..requiredParameters.add(_param('violations', 'List<FieldViolation>'))
    ..body = Block.of([
      _if(
        refer('value').isA(referType('Uri')),
        refer('value').returned.statement,
      ),
      _if(
        refer('value').isA(referType('String')),
        Block.of([
          declareFinal('parsed')
              .assign(refer('Uri').property('tryParse').call([refer('value')]))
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
          expected: literalString('Uri (String)'),
        ),
      ]).statement,
      literalNull.returned.statement,
    ]);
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
    ..body = Block.of([
      _if(
        refer('value').isA(referType('Map<String, Object?>')),
        refer('value').returned.statement,
      ),
      _if(
        refer('value').isA(referType('Map')),
        refer('Map<Object?, Object?>')
            .property('of')
            .call([refer('value')])
            .returned
            .statement,
      ),
      refer('violations').property('add').call([
        _violation(
          path: refer('path'),
          expected: literalString('Map<Object?, Object?>'),
        ),
      ]).statement,
      literalNull.returned.statement,
    ]);
});

/// Decodes an enum that declares its own wire codec — a static
/// `fromWire(String)` plus an instance `toWire()` (issue #1719) — by calling
/// `<T>.fromWire(raw)` and falling back to the name-based tolerant resolution
/// when the wire value is not a `String` or `fromWire` rejects it.
///
/// `fromWire` may THROW on an unknown member (the vendure `LanguageCode` throws
/// `ArgumentError`), and the generated codec must not propagate that: the catch
/// falls through to `ZorphyPatchWire.enumByName`, so `unknownEnumValue` and the
/// decode `mode` behave exactly as on the name path — a `FieldViolation` under
/// strict mode, the fallback under tolerant. An unrecognized wire value can
/// never throw out of `fromWire`.
Method _boundaryEnumFromWireHelper() => Method((m) {
  m
    ..name = '_boundaryEnumFromWire'
    ..types.add(
      TypeReference(
        (t) => t
          ..symbol = 'T'
          ..bound = referType('Enum'),
      ),
    )
    ..returns = refer('T?')
    ..requiredParameters.addAll([
      _param('values', 'List<T>'),
      _param('raw', 'Object?'),
      _param('parse', 'T? Function(String)'),
      _param('path', 'String'),
      _param('violations', 'List<FieldViolation>'),
    ])
    ..optionalParameters.add(
      Parameter(
        (p) => p
          ..name = 'unknownValue'
          ..type = referType('T?')
          ..named = true
          ..defaultTo = Code('null'),
      ),
    )
    ..optionalParameters.add(
      Parameter(
        (p) => p
          ..name = 'mode'
          ..type = referType('ZorphyWireMode')
          ..named = true
          ..defaultTo = Code('ZorphyWireMode.tolerant'),
      ),
    )
    ..body = Block.of([
      _if(
        refer('raw').isA(referType('String')),
        // The try/catch guards `fromWire`: it may throw on an unknown member
        // and the codec must not propagate it. The catch returns the name-based
        // resolution (never empty — no `empty_catches` lint), and a `null`
        // result from a non-throwing `fromWire` also falls through to the final
        // return below.
        Try(
          (t) => t
            ..body = Block.of([
              declareFinal('parsed')
                  .assign(refer('parse').call([refer('raw')]))
                  .statement,
              _if(
                refer('parsed').notEqualTo(literalNull),
                refer('parsed').returned.statement,
              ),
            ])
            ..catches.add(
              Catch(
                (c) => c
                  ..on = refer('Object')
                  ..body = _enumByNameCall.returned.statement,
              ),
            ),
        ),
      ),
      _enumByNameCall.returned.statement,
    ]);
});

/// The typed `ZorphyPatchWire.enumByName` invocation with explicit type
/// argument `T` and the `unknownValue` / `mode` named arguments.
Expression get _enumByNameCall => refer('ZorphyPatchWire')
    .property('enumByName')
    .call(
      [refer('values'), refer('raw'), refer('path'), refer('violations')],
      {'unknownValue': refer('unknownValue'), 'mode': refer('mode')},
      [refer('T')],
    );

Parameter _param(String name, String type) => Parameter((p) {
  p
    ..name = name
    ..type = referType(type);
});
