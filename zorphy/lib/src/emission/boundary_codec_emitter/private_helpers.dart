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

/// [_strip] plus a trailing `?`: the spelling the wire-codec maps are keyed
/// by, since a nullable collection element decodes through its bare codec.
String _stripNullable(String type) {
  final stripped = _strip(type);
  return stripped.endsWith('?')
      ? stripped.substring(0, stripped.length - 1).trim()
      : stripped;
}

/// Splits `A, B<C, D>` into `['A', 'B<C, D>']` on top-level commas.
List<String> _splitArguments(String input) => splitTopLevel(input);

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

/// A documented throw for a non-leaf base with no local concrete subtype
/// (#1399): this library cannot deserialize an abstract base, and a
/// `fromTrusted` call would not compile on it. The signature (knobs, generic
/// decoders) is the normal `fromWire`'s; only the body throws.
List<Code> _foreignBaseStub(ZorphyNodeIr node) {
  final message =
      '${node.cleanName} is an abstract base with no concrete subtype in '
              'this library; deserialize a concrete subtype instead.'
          .replaceAll(r'$', r'\$');
  return [Code("throw UnsupportedError('$message');")];
}
