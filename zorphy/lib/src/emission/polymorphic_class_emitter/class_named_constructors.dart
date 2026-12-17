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
    // ignore: avoid_print
    print(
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
          parameter.type?.symbol ??
          (parameter.toThis ? fieldTypes[parameter.name] : null);

  final String name;
  final bool required;

  /// The parameter's type as source text; `null` is `dynamic` (an untyped
  /// plain parameter).
  final String? type;
}

/// Whether a value of type [from] can be passed where [to] is expected.
///
/// Both are source text, and only an exact match (or an absent type on
/// either side, which is `dynamic`) is provably assignable without a subtype
/// oracle. A mismatch is treated as incompatible: the mirror skips rather
/// than emitting a redirect the analyzer would reject.
bool _assignableType(String? from, String? to) {
  if (from == null || to == null) return true;
  return from == to;
}
