/// Named-constructor mirroring and constructor-signature compatibility.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

extension _PolymorphicNamedConstructors on PolymorphicClassEmitter {
  /// One mirrored named constructor: the parameter list and the initializer
  /// list (or redirect) as the spec declared them. [fieldTypes] resolves an
  /// untyped field formal to the type its storage already has.
  Constructor _namedConstructor(
    ZorphyNodeIr node,
    ZorphyNamedConstructorIr source,
    Map<String, String> fieldTypes,
  ) {
    return Constructor((ctor) {
      ctor.name = source.name;
      ctor.constant = source.isConst;
      if (source.isFactory) ctor.factory = true;
      ctor.docs.addAll(source.documentation);
      // A collection field formal stores the caller's collection as-is (a
      // field formal cannot snapshot): say so where the mirror hands out a
      // mutable-collection entry point, and name the seam that copies.
      if (source.parameters.any(
        (parameter) =>
            parameter.isFieldFormal &&
            _collectionType(fieldTypes[parameter.name] ?? '') != null,
      )) {
        ctor.docs.addAll(const [
          '///',
          '/// The collection parameters are FIELD FORMALS: this constructor',
          "/// does not copy them, so a mutable collection handed here becomes",
          "/// this value's contents. Pass an immutable collection, or use",
          '/// [fromTrusted], which snapshots every collection it is handed.',
        ]);
      }
      for (final parameter in source.parameters) {
        final emitted = Parameter((spec) {
          spec.name = parameter.name;
          if (parameter.isFieldFormal) {
            spec.toThis = true;
            // A field formal MAY carry its own type, narrower than the
            // field's (`int this.n` on a `num n`): dropping it would widen
            // the generated parameter and accept what the spec rejects. The
            // implicit type (the field's own) is left off so the mirror stays
            // byte-identical to the source.
            final type = parameter.type;
            if (type != null) {
              final lowered = _lowerType(type);
              if (fieldTypes[parameter.name] != lowered) {
                spec.type = referType(lowered);
              }
            }
          } else if (parameter.type != null) {
            spec.type = referType(_lowerType(parameter.type!));
          }
          if (parameter.isNamed) {
            spec.named = true;
            spec.required = parameter.isRequired;
          }
          final defaultValue = parameter.defaultValue;
          if (defaultValue != null) {
            spec.defaultTo = Code(_rewriteVariants(defaultValue));
          }
        });
        if (parameter.isNamed || parameter.isOptionalPositional) {
          ctor.optionalParameters.add(emitted);
        } else {
          ctor.requiredParameters.add(emitted);
        }
      }
      for (final initializer in source.initializers) {
        ctor.initializers.add(Code(_rewriteVariants(initializer)));
      }
      final target = source.redirectTarget;
      if (target != null) {
        final name = _redirectTargetName(target, node) ?? '';
        ctor.redirect = refer(
          name.isEmpty ? node.cleanName : '${node.cleanName}.$name',
        );
      }
    });
  }

  void _logNamedSkipped(ZorphyNodeIr node, String name, String why) {
    _log.warning(
      'zorphy: value ${node.cleanName} — skipped named constructor '
      '"$name": $why',
    );
  }
}

/// The parameter shape of one constructor the generated class declares, used
/// to decide whether a mirrored redirect can legally target it.
///
/// The alias forwards its positional arguments in order and its named ones by
/// name, so legality is a question about THIS shape: the target must accept
/// every forwarded argument, must not require one the alias does not supply,
/// and a `const` alias may only redirect to a `const` target.
final class _ConstructorSignature {
  _ConstructorSignature._({
    required this.isConst,
    required this.requiredPositional,
    required this.optionalPositional,
    required this.named,
  });

  /// Reads a code_builder [constructor] as the analyzer will see it;
  /// [fieldTypes] resolves an untyped field formal to its field's type.
  factory _ConstructorSignature.of(
    Constructor constructor,
    Map<String, String> fieldTypes,
  ) {
    final requiredPositional = <_ParamShape>[];
    final optionalPositional = <_ParamShape>[];
    final named = <String, _ParamShape>{};
    for (final parameter in constructor.requiredParameters) {
      requiredPositional.add(_ParamShape.of(parameter, fieldTypes));
    }
    for (final parameter in constructor.optionalParameters) {
      final shape = _ParamShape.of(parameter, fieldTypes);
      if (parameter.named) {
        named[shape.name] = shape;
      } else {
        optionalPositional.add(shape);
      }
    }
    return _ConstructorSignature._(
      isConst: constructor.constant,
      requiredPositional: requiredPositional,
      optionalPositional: optionalPositional,
      named: named,
    );
  }

  final bool isConst;
  final List<_ParamShape> requiredPositional;
  final List<_ParamShape> optionalPositional;
  final Map<String, _ParamShape> named;

  int get positionalCount =>
      requiredPositional.length + optionalPositional.length;

  _ParamShape positionalAt(int index) => index < requiredPositional.length
      ? requiredPositional[index]
      : optionalPositional[index - requiredPositional.length];

  /// Whether a constructor with this parameter list may redirect to
  /// [target].
  bool canRedirectTo(_ConstructorSignature target) {
    // A const redirecting factory may only target a const constructor.
    if (isConst && !target.isConst) return false;
    // Positional arguments are forwarded in order: the target must accept
    // every one, and must not require more than are supplied.
    if (positionalCount < target.requiredPositional.length) return false;
    if (positionalCount > target.positionalCount) return false;
    for (var index = 0; index < positionalCount; index++) {
      if (!_assignableType(
        positionalAt(index).type,
        target.positionalAt(index).type,
      )) {
        return false;
      }
    }
    // A named argument is forwarded by name: the target must declare it...
    for (final entry in named.entries) {
      final targetParam = target.named[entry.key];
      if (targetParam == null) return false;
      if (!_assignableType(entry.value.type, targetParam.type)) return false;
    }
    // ...and every required named parameter of the target must be supplied.
    for (final entry in target.named.entries) {
      if (entry.value.required && !named.containsKey(entry.key)) return false;
    }
    return true;
  }
}

/// One parameter of a [_ConstructorSignature].
final class _ParamShape {
  _ParamShape.of(Parameter parameter, Map<String, String> fieldTypes)
    : name = parameter.name,
      required = parameter.required,
      type =
          _typeSource(parameter.type) ??
          (parameter.toThis ? fieldTypes[parameter.name] : null);

  final String name;
  final bool required;

  /// The parameter's type as source text; `null` is `dynamic` (an untyped
  /// plain parameter).
  final String? type;
}

/// The full source text of a code_builder [type] (`List<int>`, `String?`), or
/// `null` when the parameter carries no explicit type.
///
/// [Reference.symbol] alone is only the base name of a non-nullable generic
/// (`List<int>` stores `symbol = 'List'` and the arguments in `types`), so the
/// arguments are rendered back for the comparator to see them.
String? _typeSource(Reference? type) {
  if (type == null) return null;
  final symbol = type.symbol;
  if (symbol == null || symbol.isEmpty) return null;
  if (type is TypeReference && type.types.isNotEmpty) {
    final base = '$symbol<${type.types.map(_typeSource).join(', ')}>';
    return type.isNullable == true ? '$base?' : base;
  }
  return symbol;
}

/// Whether a value of type [from] can be passed where [to] is expected.
///
/// Both are source text. An exact match (or an absent type on either side,
/// which is `dynamic`) is assignable. Beyond that this compares GENERIC
/// parameter shapes (#1506): `Object?`/`dynamic` targets accept any source, an
/// `Object` target accepts any non-nullable source (never a nullable one or
/// `Null`), a `dynamic` source is assignable to any target, covariant
/// collection generics recurse into their type arguments with the same rules
/// (Dart generics are covariant), and the numeric subtyping `int`/`double` <:
/// `num` is honored. Nullability must agree (a nullable source does not flow to
/// a non-nullable target). A mismatch is treated as incompatible: the mirror
/// skips rather than emitting a redirect the analyzer would reject. The
/// covariant-base restriction keeps the recursion sound for the built-in
/// collection generics and refuses anything unproven.
bool _assignableType(String? from, String? to) {
  if (from == null || to == null) return true;
  if (from == to) return true;
  final f = from.trim();
  final t = to.trim();
  if (f == t) return true;
  // Tops: `Object?`/`dynamic` accept any source; a dynamic source flows to any
  // target. `Object` is handled separately: it accepts non-nullable sources
  // only (never a nullable source or `Null`).
  if (_isTopType(t) || f == 'dynamic') return true;
  if (_isTopType(f)) {
    // An Object? source is not concrete-assignable.
    return false;
  }
  if (t == 'Object') return !f.endsWith('?') && f != 'Null';
  // Nullability must agree for a redirect.
  if (f.endsWith('?') != t.endsWith('?')) return false;
  final fBase = _stripNullable(f);
  final tBase = _stripNullable(t);
  // Generic with a covariant collection base: compare type arguments recursively.
  final fGen = _splitGeneric(fBase);
  final tGen = _splitGeneric(tBase);
  if (fGen != null && tGen != null && fGen.base == tGen.base) {
    if (!_covariantGenericBases.contains(fGen.base)) return false;
    if (fGen.args.length != tGen.args.length) return false;
    for (var i = 0; i < fGen.args.length; i++) {
      if (!_assignableType(fGen.args[i], tGen.args[i])) return false;
    }
    return true;
  }
  // Numeric subtyping: int/double <: num (int is NOT a subtype of double).
  if (_isNumericSubtype(fBase, tBase)) return true;
  return false;
}

/// The built-in generics Dart declares covariant (no `in` modifiers), so a
/// redirect between same-base instantiations may recurse into their arguments.
const _covariantGenericBases = <String>{
  'List',
  'Set',
  'Map',
  'Future',
  'Stream',
  'Iterable',
  'Sequence',
  'Queue',
};

bool _isTopType(String type) => type == 'dynamic' || type == 'Object?';

String _stripNullable(String type) =>
    type.endsWith('?') ? type.substring(0, type.length - 1) : type;

bool _isNumericSubtype(String from, String to) =>
    (from == 'int' || from == 'double') && to == 'num';

/// Splits `Base<a, b>` into its base and top-level type arguments, or `null`
/// when [type] is not a generic type application (or the base is not an
/// identifier). Angle-bracket nesting and nested commas are respected.
({String base, List<String> args})? _splitGeneric(String type) {
  final open = type.indexOf('<');
  if (open <= 0) return null;
  final close = _matchingAngle(type, open);
  if (close != type.length - 1) return null;
  final base = type.substring(0, open);
  if (!_isIdentifier(base)) return null;
  final inner = type.substring(open + 1, close);
  final args = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < inner.length; i++) {
    final c = inner[i];
    if (c == '<') depth++;
    if (c == '>') depth--;
    if (c == ',' && depth == 0) {
      args.add(inner.substring(start, i).trim());
      start = i + 1;
    }
  }
  args.add(inner.substring(start).trim());
  return (base: base, args: args);
}

int _matchingAngle(String type, int open) {
  var depth = 0;
  for (var i = open; i < type.length; i++) {
    if (type[i] == '<') depth++;
    if (type[i] == '>') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

bool _isIdentifier(String s) {
  if (s.isEmpty) return false;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    final ok = i == 0
        ? _isLetter(c) || c == 0x5F || c == 0x24
        : _isLetter(c) || _isDigit(c) || c == 0x5F || c == 0x24;
    if (!ok) return false;
  }
  return true;
}

bool _isLetter(int c) =>
    (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
