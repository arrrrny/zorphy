/// The `<Name>CopyWith` surface of an emitted intent: the interface, its
/// carrier, and the ancestor/collection predicates that decide both.
///
/// Part of `intent_emitter.dart`; see the facade for the emitter. Split out
/// of `class_members.dart` when that part crossed the module ceiling (#1026)
/// — the members are behaviour-identical, they simply live in their own
/// extension on [IntentEmitter] now.
part of '../intent_emitter.dart';

extension _IntentCopyWithMembers on IntentEmitter {
  /// The `<Name>CopyWith` interface plus its `_<Name>CopyWith` carrier.
  ///
  /// The carrier rebuilds through the intent's own named constructor (an
  /// intent has no `fromTrusted`), so every payload field is passed
  /// explicitly.
  List<Spec> _copyWithCarrierSpecs(
    ZorphyNodeIr node,
    List<ZorphyFieldIr> fields, {
    // A non-leaf cross-library base (#1399) emits its interface but no
    // carrier impl: an abstract intent cannot be constructed, so the carrier's
    // rebuild call could never be valid.
    bool includeCarrierImpl = true,
  }) {
    final interfaceName = '${node.cleanName}CopyWith';
    final carrierName = '_${node.cleanName}CopyWith';
    final typeArgs = _typeArgumentList(node);
    final selfType = '${node.cleanName}$typeArgs';
    final superInterface = _superCopyWithInterface(node);

    String paramType(ZorphyFieldIr field) {
      if (field.isNullable) return _dartType(field);
      final bare = _stripGeneratorPrefix(field.type).trim();
      // `dynamic?` is just `dynamic`, and the analyzer reports the redundant
      // `?` as `unnecessary_question_mark` (--fatal-infos).
      return bare == 'dynamic' ? 'dynamic' : '$bare?';
    }

    final specs = <Spec>[
      Class((c) {
        c
          ..name = interfaceName
          ..abstract = true
          ..modifier = ClassModifier.interface;
        if (superInterface != null) c.implements.add(refer(superInterface));
        for (final parameter in node.typeParameters) {
          c.types.add(PolymorphicClassEmitter.genericParameterSpec(parameter));
        }
        c.methods.add(
          Method((m) {
            m
              ..name = 'call'
              ..returns = refer(selfType);
            for (final field in fields) {
              m.optionalParameters.add(
                Parameter((p) {
                  p.name = field.name;
                  p.named = true;
                  if (field.isNullable &&
                      !_isTypeParameterField(node, field) &&
                      _stripGeneratorPrefix(field.type).trim() != 'dynamic') {
                    // #1387: widen a concrete NULLABLE field to
                    // `Object? = _sentinel` in the PUBLIC interface too
                    // (matching the carrier) so the interface itself expresses
                    // "omitted keeps / null clears" instead of typing the
                    // narrowed nullable with no sentinel default. A `dynamic`
                    // field stays `dynamic` here (the carrier widens it; #1137
                    // pins the interface as dynamic), a type-parameter field
                    // (`List<T>?`) keeps its declared generic type so an
                    // ancestor interface never leaves a generic child's
                    // `List<T>?` override invalid, and non-nullable fields are
                    // untouched.
                    p.type = refer('Object?');
                    p.defaultTo = Code(sentinel);
                  } else if (superInterface != null &&
                      !_isTypeParameterField(node, field) &&
                      _ancestorWidensField(node, field)) {
                    // Match the ancestor's `Object?` parameter (no default) so
                    // the inherited override stays valid.
                    p.type = refer('Object?');
                  } else {
                    p.type = refer(paramType(field));
                  }
                }),
              );
            }
          }),
        );
      }),
    ];
    if (!includeCarrierImpl) return specs;
    specs.add(
      Class((c) {
        c
          ..name = carrierName
          ..modifier = ClassModifier.final$;
        for (final parameter in node.typeParameters) {
          c.types.add(PolymorphicClassEmitter.genericParameterSpec(parameter));
        }
        c.implements.add(refer('$interfaceName$typeArgs'));
        c.fields.add(
          Field((f) {
            f
              ..name = '_value'
              ..modifier = FieldModifier.final$
              ..type = refer(selfType);
          }),
        );
        c.constructors.add(
          Constructor((ctor) {
            ctor
              ..constant = true
              ..requiredParameters.add(
                Parameter((p) {
                  p
                    ..name = '_value'
                    ..toThis = true;
                }),
              );
          }),
        );
        c.methods.add(
          Method((m) {
            m
              ..name = 'call'
              ..returns = refer(selfType)
              ..annotations.add(refer('override'));
            for (final field in fields) {
              m.optionalParameters.add(
                Parameter((p) {
                  p
                    ..name = field.name
                    ..named = true
                    ..type = refer('Object?');
                  if (_usesSentinel(field)) p.defaultTo = Code(sentinel);
                }),
              );
            }
            // A non-sentinel field's `== null` check promotes the parameter
            // to non-null, so its cast goes through `promotedCast`; the
            // sentinel arm's `_zorphyCopyWithIdentical` check does not
            // promote, so it keeps `narrowingCast` (issue #1160).
            final args = [
              for (final field in fields)
                if (_usesSentinel(field))
                  '${field.name}: _zorphyCopyWithIdentical(${field.name}, '
                      '$sentinel) ? _value.${field.name} : '
                      '${helpers.narrowingCast(field.name, _dartType(field))}'
                else
                  '${field.name}: ${field.name} == null '
                      '? _value.${field.name} : '
                      '${helpers.promotedCast(field.name, _stripGeneratorPrefix(field.type))}',
            ];
            final body = args.isEmpty
                ? 'return $selfType();'
                : 'return $selfType(${args.join(', ')});';
            // Reading `_value` keeps the carrier's field used for a nullary
            // intent, exactly as the archetype carrier does.
            m.body = Code('_value;\n$body');
          }),
        );
      }),
    );
    return specs;
  }

  /// Whether [field]'s `copyWith` parameter defaults to the sentinel: a
  /// nullable field (where `null` means clear) or a plain `dynamic` one
  /// (which admits null without a source `?`, #433).
  bool _usesSentinel(ZorphyFieldIr field) =>
      field.isNullable || _stripGeneratorPrefix(field.type).trim() == 'dynamic';

  /// Whether an ancestor declares [field]'s name with a sentinel-widened
  /// parameter (nullable/dynamic, not a type-parameter field), so a child
  /// interface that implements the foreign ancestor interface must stay at
  /// least `Object?` for that inherited name to remain a valid override.
  bool _ancestorWidensField(ZorphyNodeIr node, ZorphyFieldIr field) =>
      node.superTypes.any(
        (ancestor) => ancestor.fields.any(
          (f) =>
              f.name == field.name &&
              _usesSentinel(f) &&
              !_isTypeParameterField(ancestor, f),
        ),
      );

  /// Whether [field]'s type references any of [node]'s generic type
  /// parameters (bare, bounded, or inside a compound type).
  bool _isTypeParameterField(ZorphyNodeIr node, ZorphyFieldIr field) {
    final parameters = node.typeParameters.map(_bareTypeName).toList();
    if (parameters.isEmpty) return false;
    final alternation = parameters.map(RegExp.escape).join('|');
    return RegExp(r'\b(?:' + alternation + r')\b').hasMatch(field.type);
  }

  /// Whether [field]'s `==`/`hashCode` must go through the dynamic collection
  /// helpers: a declared `List`/`Set`/`Map`, or a type-parameter-typed field.
  bool _comparesByContent(ZorphyNodeIr node, ZorphyFieldIr field) {
    final bare = _stripQuestionMark(_dartType(field)).trim();
    if (bare.startsWith('List<') ||
        bare.startsWith('Set<') ||
        bare.startsWith('Map<')) {
      return true;
    }
    return node.typeParameters.any(
      (parameter) => _bareTypeName(parameter) == bare,
    );
  }

  /// [type] without one trailing nullable suffix.
  String _stripQuestionMark(String type) {
    final trimmed = type.trim();
    return trimmed.endsWith('?')
        ? trimmed.substring(0, trimmed.length - 1).trim()
        : trimmed;
  }

  /// The node's type-argument list (`<T, U>`), empty when it is not generic.
  String _typeArgumentList(ZorphyNodeIr node) => node.typeParameters.isEmpty
      ? ''
      : '<${node.typeParameters.map(_bareTypeName).join(', ')}>';

  /// The `<Super>CopyWith` interface a leaf's own interface must implement:
  /// the nearest ancestor that is a leaf IN ITS OWN library (it emits a
  /// `copyWith` getter the child's getter overrides).
  String? _superCopyWithInterface(ZorphyNodeIr node) {
    for (final candidate in node.superTypes) {
      // A superclass exposes a `copyWith` getter when it is a local leaf
      // (concrete leaf in its own library) OR a cross-library base (an
      // abstract `copyWith` getter with its `XCopyWith` interface, #1399).
      // A cross-library base that also carries a same-library subtype is not a
      // local leaf, so only accepting local leaves left the child's interface
      // un-implemented and failed `invalid_override` on the inherited
      // `copyWith` getter.
      if (_isLocalLeaf(candidate) || _isCrosslibBase(candidate)) {
        // `ParentCopyWith<... parent's own type arguments ...>`, so the
        // child's interface must implement exactly that instantiation. The
        // IR does not record which child type argument was written for each
        // parent parameter, so only the arity can be checked: a mismatch
        // would emit `ParentCopyWith<T, U>` against a one-parameter parent
        // and the library would not compile. Refuse loudly instead.
        if (candidate.typeParameters.length != node.typeParameters.length) {
          throw ArgumentError.value(
            node.cleanName,
            'copyWith interface',
            '${node.cleanName} declares ${node.typeParameters.length} type '
                'parameter(s) but its intent ancestor ${candidate.cleanName} '
                'declares ${candidate.typeParameters.length}; the generated '
                '`${candidate.cleanName}CopyWith` interface cannot be '
                'implemented with a mismatched type-argument list, so the '
                'library would not compile. Align the two declarations.',
          );
        }
        final typeArgs = candidate.typeParameters.isEmpty
            ? ''
            : _typeArgumentList(node);
        return '${candidate.cleanName}CopyWith$typeArgs';
      }
    }
    return null;
  }

  /// Whether [node] has no subtype in the same library as itself.
  bool _isLocalLeaf(ZorphyNodeIr node) {
    final prefix = _libraryPrefixOf(node);
    for (final child in node.directSubTypes) {
      if (_libraryPrefixOf(child) == prefix) return false;
    }
    return true;
  }

  /// The full-graph node for [node] when a classIr was supplied; the pruned
  /// emit-tree node otherwise. A cross-library child is only visible on the
  /// full graph — `_prune` strips it from the emit tree before the walk.
  ZorphyNodeIr _fullNode(ZorphyNodeIr node) =>
      _classIr?.nodes[node.qualifiedName] ?? node;

  /// Whether [node] is a non-leaf base with at least one subtype declared in a
  /// different library — it emits an abstract `copyWith` getter + its
  /// `XCopyWith` interface (but no concrete carrier, #1399) and is therefore
  /// a valid super-interface for a child's `CopyWith`, like a local leaf.
  bool _isCrosslibBase(ZorphyNodeIr node) {
    final full = _fullNode(node);
    if (full.isConcreteLeaf) return false;
    final prefix = _libraryPrefixOf(full);
    return full.directSubTypes.any((c) => _libraryPrefixOf(c) != prefix);
  }
}
