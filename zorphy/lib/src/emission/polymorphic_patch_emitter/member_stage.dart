/// Member-builder stage: the shared spec builders, diff/apply/compose helpers
/// and the wire read/write expressions.
///
/// Part of `polymorphic_patch_emitter.dart`; the facade owns the public emit
/// entry points, and this extension carries the stage bodies the sharded
/// mutation gate partitions by file (#1049).
part of '../polymorphic_patch_emitter.dart';

/// The key [field] takes on the patch wire: its declared override, else its
/// Dart name (zorphy#1025).
String _wireKey(NameTypeClassComment field) => field.wireName ?? field.name;

extension _PolymorphicPatchMemberStage on PolymorphicPatchEmitter {
  // ── shared member builders ──────────────────────────────────────────────

  /// The field's type as a CONCRETE, `$`-free spelling.
  ///
  /// `metadata.allFields` carries the interface's own declaration, so a nested
  /// value type arrives as `$DraftA`. A `PatchValue<$DraftA>` does not compile
  /// — `$`-classes are interfaces with no concrete getter — and its
  /// `valueOrNull` would be `$DraftA?`, so `apply` could not hand it to the
  /// concrete `copyWith(payload: …)` (`argument_type_not_assignable`, seen on
  /// the covariant_nested fixture). The generators that consume these specs
  /// all work in the concrete space, so the patch surface must too.
  String _concreteType(String? type) =>
      helpers.replaceDollarTypesWithConcrete(type ?? '');

  /// Whether a declared field type is a collection compared by content
  /// (`List`/`Map`/`Set`). Dart compares collections by identity, so a
  /// content-equal copy with fresh allocations would otherwise record a
  /// spurious change and conflict with a concurrent genuine edit (#215).
  bool _isCollectionType(String type) {
    final bare = type.replaceAll('?', '').trim();
    return bare.startsWith('List<') ||
        bare.startsWith('Map<') ||
        bare.startsWith('Set<');
  }

  /// Whether [field] is a non-nullable `List<E>` whose element type carries a
  /// stable identity, so its diff can be element-level (#1001).
  bool _carriesListDelta(NameTypeClassComment field) {
    final type = _concreteType(field.type).trim();
    if (type.endsWith('?') || field.elementKey == null) return false;
    return _listElementType(type) != null;
  }

  /// Whether [field] is a non-nullable `Map<K, V>` (#1001).
  bool _carriesMapDelta(NameTypeClassComment field) {
    final type = _concreteType(field.type).trim();
    if (type.endsWith('?') || !type.startsWith('Map<')) return false;
    final args = _typeArguments(type);
    return args != null && args.length == 2;
  }

  bool _carriesDelta(NameTypeClassComment field) =>
      _carriesListDelta(field) || _carriesMapDelta(field);

  /// The non-nullable element type of a non-nullable `List<E>`, or `null`.
  String? _listElementType(String type) {
    final trimmed = type.trim();
    if (trimmed.endsWith('?') || !trimmed.startsWith('List<')) return null;
    final args = _typeArguments(trimmed);
    if (args == null || args.length != 1) return null;
    return args.single.endsWith('?') ? null : args.single;
  }

  /// The `final <member> = …` line a `diff` emits for [field].
  ///
  /// A delta-capable field is diffed into a [PatchValue.delta]: a keyed list
  /// through [ListPatchDelta.diffKeyed], a map through [MapPatchDelta.diff].
  /// Everything else keeps the wholesale [PatchValue.set] (#1001).
  String _diffLine(NameTypeClassComment field) {
    final member = _memberName(field.name);
    final type = _concreteType(field.type);
    final changed = _isCollectionType(type)
        ? '!zorphyCollectionEquals(previous.$member, next.$member)'
        : 'previous.$member != next.$member';
    final String value;
    if (_carriesListDelta(field)) {
      value =
          'PatchValue<$type>.delta(ListPatchDelta.diffKeyed('
          'previous.$member, next.$member, '
          'keyOf: (element) => element.${field.elementKey}))';
    } else if (_carriesMapDelta(field)) {
      value =
          'PatchValue<$type>.delta('
          'MapPatchDelta.diff(previous.$member, next.$member))';
    } else {
      value = 'PatchValue<$type>.set(next.$member)';
    }
    return 'final patch_$member = $changed '
        '? $value '
        ': const PatchValue<$type>.unchanged();';
  }

  /// One `copyWith` argument an `apply` writes for [field].
  ///
  /// [narrowedType] is the leaf's declared type when a shared/intermediate arm
  /// dispatches to a subtype that narrows the field: the delta's result is
  /// cast to it exactly like the set value is.
  String _applyArgument(NameTypeClassComment field, {String? narrowedType}) {
    final name = _memberName(field.name);
    if (!_carriesDelta(field)) {
      final value = narrowedType == null
          ? 'this.$name.valueOrNull'
          : 'this.$name.valueOrNull as $narrowedType';
      return '$name: this.$name.isUnchanged ? target.$name : $value,';
    }
    final delta = 'this.$name.deltaOrNull!.apply(target.$name)';
    final written = narrowedType == null ? delta : '$delta as $narrowedType';
    return '$name: this.$name.isUnchanged '
        '? target.$name '
        ': this.$name.isDelta '
        '? $written '
        ': this.$name.valueOrNull,';
  }

  /// One argument `compose` passes to the new patch for [field].
  String _composeArgument(NameTypeClassComment field) {
    final name = _memberName(field.name);
    if (!_carriesDelta(field)) {
      return '$name: next.$name.isUnchanged ? this.$name : next.$name';
    }
    return '$name: next.$name.isUnchanged '
        '? this.$name '
        ': next.$name.isSet '
        '? next.$name '
        ': this.$name.isUnchanged '
        '? next.$name '
        ': this.$name.isDelta '
        '? PatchValue.delta('
        'this.$name.deltaOrNull!.compose(next.$name.deltaOrNull!)) '
        ': PatchValue.set('
        'next.$name.deltaOrNull!.apply(this.$name.valueOrNull!))';
  }

  /// One argument `invert` passes to the new patch for [field].
  String _invertArgument(NameTypeClassComment field) {
    final name = _memberName(field.name);
    if (!_carriesDelta(field)) {
      return '$name: this.$name.isUnchanged '
          '? const PatchValue.unchanged() '
          ': PatchValue.set(before.$name)';
    }
    return '$name: this.$name.isUnchanged '
        '? const PatchValue.unchanged() '
        ': this.$name.isDelta '
        '? PatchValue.delta('
        'this.$name.deltaOrNull!.invert(before.$name)) '
        ': PatchValue.set(before.$name)';
  }

  /// The `toWire` lines for [field]: a whole-value set encodes as before, a
  /// delta encodes its ops with every element in its wire spelling (#1001).
  String _wireLines(NameTypeClassComment field) {
    final name = _memberName(field.name);
    final literal = dartStringLiteral(_wireKey(field));
    final set =
        'if (this.$name.isSet) '
        'wire[$literal] = '
        '${_wireEncodeExpression(field, 'this.$name.valueOrNull')};';
    if (_carriesListDelta(field)) {
      final element = _listElementType(_concreteType(field.type))!;
      final encoded = _encodeValue(element, 'element', field.enumElementTypes);
      return '$set '
          'if (this.$name.isDelta) wire[$literal] = '
          '(this.$name.deltaOrNull! as ListPatchDelta<$element>)'
          '.mapElements((element) => $encoded).toWire();';
    }
    if (_carriesMapDelta(field)) {
      final args = _typeArguments(_concreteType(field.type))!;
      final encodedKey = _encodeValue(args[0], 'key', field.enumElementTypes);
      final encodedValue = _encodeValue(
        args[1],
        'value',
        field.enumElementTypes,
      );
      return '$set '
          'if (this.$name.isDelta) wire[$literal] = '
          '(this.$name.deltaOrNull! as MapPatchDelta<${args[0]}, ${args[1]}>)'
          '.mapEntries('
          'key: (key) => $encodedKey, '
          'value: (value) => $encodedValue)'
          '.toWireSteps();';
    }
    return set;
  }

  /// The abstract `changedPaths` the sealed root declares, so a root-typed
  /// patch still reaches the element-level pointers (#1001).
  Method _changedPathsDeclaration() => Method((m) {
    m
      ..name = 'changedPaths'
      ..type = MethodType.getter
      ..returns = referType('Set<String>');
    m.annotations.add(refer('override'));
  });

  /// The `changedPaths` getter: each field's element pointers folded under
  /// its wire name, so a delta reports `/offers/offer-42` while a whole-value
  /// set reports `/offers` (#846, #1001).
  ///
  /// The field's head pointer is the `static const String <field>Pointer` the
  /// owning ENTITY declares — [pointerConstNames] is that allocation, published
  /// by `JsonPointerEmitter.pointerConstNames` — so a field carries exactly ONE
  /// `'/field'` literal in the generated library: the patch class reads the
  /// constant instead of re-emitting it (the `#802`/`#803` dedup, extended to
  /// the element pointers `#1001` added). A field the allocation does not name
  /// (an emitter driven without one) keeps the literal, which is why this
  /// stays byte-identical for a direct `emitStandalone`/`emitRoot` caller.
  Method _changedPathsGetter(
    List<NameTypeClassComment> fields, {
    required String entityName,
    required bool overridesRoot,
    Map<String, String> pointerConstNames = const {},
  }) => Method((m) {
    m
      ..name = 'changedPaths'
      ..type = MethodType.getter
      ..returns = referType('Set<String>');
    if (overridesRoot) m.annotations.add(refer('override'));
    final lines = <String>['final paths = <String>{};'];
    for (final field in fields) {
      // An ignored field is not on the wire, so it contributes no path.
      if (field.ignore) continue;
      final name = _memberName(field.name);
      final constant = pointerConstNames[field.name];
      final head = constant == null
          ? dartStringLiteral('/${_wireKey(field)}')
          : '$entityName.$constant';
      final tail = constant == null
          ? "'/${dartStringContents(_wireKey(field))}\$pointer'"
          : "'\${$entityName.$constant}\$pointer'";
      lines
        ..add('for (final pointer in this.$name.changedPaths) {')
        ..add('  paths.add(pointer.isEmpty ? $head : $tail);')
        ..add('}');
    }
    lines.add('return paths;');
    m.body = Code(lines.join('\n'));
  });

  Method _patchValueGetter(NameTypeClassComment field) => Method((m) {
    m
      ..name = _memberName(field.name)
      ..type = MethodType.getter
      ..returns = referType('PatchValue<${_concreteType(field.type)}>');
  });

  Field _patchValueField(
    NameTypeClassComment field, {
    required bool overridesRoot,
  }) => Field((f) {
    f
      ..name = _memberName(field.name)
      ..modifier = FieldModifier.final$
      ..type = referType('PatchValue<${_concreteType(field.type)}>');
    if (overridesRoot) f.annotations.add(refer('override'));
  });

  Parameter _fieldParameter(NameTypeClassComment field) => Parameter((p) {
    p
      ..name = _memberName(field.name)
      ..named = true
      ..defaultTo = const Code('const PatchValue.unchanged()')
      ..type = referType('PatchValue<${_concreteType(field.type)}>');
  });

  Code _fieldInitializer(NameTypeClassComment field) {
    final name = _memberName(field.name);
    return Code('$name = $name');
  }

  /// `bool get isEmpty` — every declared field is unchanged.
  Method _isEmptyGetter(List<NameTypeClassComment> fields) => Method((m) {
    m
      ..name = 'isEmpty'
      ..type = MethodType.getter
      ..returns = referType('bool');
    m.annotations.add(refer('override'));
    m.body = fields.isEmpty
        ? const Code('return true;')
        : Code(
            'return ${fields.map((f) => '${_memberName(f.name)}.isUnchanged').join(' && ')};',
          );
  });

  /// `bool get isNotEmpty` — the `ZorphyPatch` contract declares it alongside
  /// [isEmpty] with a default body, and an interface's default does NOT satisfy
  /// an implementor, so a concrete patch must restate it.
  Method _isNotEmptyGetter() => Method((m) {
    m
      ..name = 'isNotEmpty'
      ..type = MethodType.getter
      ..returns = referType('bool');
    m.annotations.add(refer('override'));
    m.body = const Code('return !isEmpty;');
  });

  /// The root's `apply`, abstract and covariant so subtypes may narrow it.
  Method _rootApplyMethod(String root) => Method((m) {
    m
      ..name = PolymorphicPatchEmitter.applyMethodName
      ..returns = referType(root)
      ..requiredParameters.add(_covariantTarget(root));
    m.annotations.add(refer('override'));
  });

  /// The root's `compose`, abstract. Takes the root patch so the whole
  /// hierarchy composes through one type.
  Method _rootComposeMethod(String root) => Method((m) {
    m
      ..name = 'compose'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'next'
            ..covariant = true
            ..type = referType('${root}Patch');
        }),
      );
    m.annotations.add(refer('override'));
  });

  /// The root's `invert`, abstract: it captures what it needs from a root.
  Method _rootInvertMethod(String root) => Method((m) {
    m
      ..name = 'invert'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'before'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));
  });

  /// The root's `toWire`, abstract.
  Method _rootToWireMethod(List<NameTypeClassComment> fields) => Method((m) {
    m
      ..name = 'toWire'
      ..returns = referType('Map<String, Object?>');
    m.annotations.add(refer('override'));
  });

  /// The root's `toEnvelope`, abstract — every concrete patch answers with the
  /// envelope its own class name requires.
  Method _rootToEnvelopeMethod(List<NameTypeClassComment> fields) =>
      Method((m) {
        m
          ..name = 'toEnvelope'
          ..returns = referType('Map<String, Object?>')
          ..optionalParameters.add(
            Parameter((p) {
              p
                ..name = 'principalKey'
                ..named = true
                ..type = referType('Object?');
            }),
          );
      });

  /// The shared patch's `apply`: dispatch each concrete subtype to its own
  /// patch, so the target keeps its subtype and its own fields survive.
  Method _sharedApplyMethod(
    String root,
    List<NameTypeClassComment> fields,
    List<String> subtypeNames,
    Map<String, Map<String, String>> subtypeFieldTypes,
  ) => Method((m) {
    m
      ..name = PolymorphicPatchEmitter.applyMethodName
      ..returns = referType(root)
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'target'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));

    final lines = <String>['if (isEmpty) return target;'];
    for (final subtypeName in subtypeNames) {
      final subtype = _clean(subtypeName);
      // Dispatch through `copyWith`, the one rebuild surface every generated
      // entity carries. Emitting `CirclePatch(...)` here would couple the root
      // to a class the root's own library may never declare — the analyze gate
      // emits roots alone, and #142 withholds sealing across libraries — so the
      // dispatch must survive a subtype patch that does not exist.
      lines.add('if (target is $subtype) {');
      // The patch carries the ROOT's declaration of each shared field, so a
      // covariant redeclaration (`$$Node.payload: $DraftA`,
      // `$Child.payload: $DraftB`) makes `valueOrNull` a `DraftA?` while this
      // arm's `copyWith(payload: …)` expects `DraftB?`. The subtype is known
      // HERE, so the narrowed type — when the subtype declares its own — is
      // what the write must cast to.
      lines.add('return target.copyWith(');
      for (final f in fields) {
        final narrowed = subtypeFieldTypes[subtype]?[f.name];
        // The entity parameter is named `target`: qualify the PATCH field
        // with `this` so a field named `target` is not shadowed by it.
        lines.add(
          '  ${_applyArgument(f, narrowedType: narrowed == null ? null : _concreteType(narrowed))}',
        );
      }
      lines.add(');');
      lines.add('}');
    }
    lines.add(
      'throw ArgumentError.value(target, \'target\', '
      '\'${root}Patch cannot apply to \${target.runtimeType}\');',
    );
    m.body = Code(lines.join('\n'));
  });

  /// The subtype's `apply`, narrowed to the subtype.
  Method _subtypeApplyMethod(
    String subtype,
    List<NameTypeClassComment> fields,
  ) => Method((m) {
    m
      ..name = PolymorphicPatchEmitter.applyMethodName
      ..returns = referType(subtype)
      ..requiredParameters.add(_covariantTarget(subtype));
    m.annotations.add(refer('override'));

    if (fields.isEmpty) {
      m.body = const Code('return target;');
      return;
    }

    // Rebuild through the entity's own copyWith: the patch never mutates, and
    // an unchanged field keeps the target's value by not being passed.
    final lines = <String>[
      'if (isEmpty) return target;',
      'return target.copyWith(',
    ];
    for (final field in fields) {
      lines.add('  ${_applyArgument(field)}');
    }
    lines.add(');');
    m.body = Code(lines.join('\n'));
  });

  /// `static diff(previous, next)` for the ABSTRACT root patch
  /// (ISSUE-0229, arrrrny/zorphy#229).
  ///
  /// The sealed root patch is abstract and cannot be instantiated, so the diff
  /// builds the concrete `<Root>SharedPatch` (which IS a `<Root>Patch`): an
  /// O(1) `identical` fast path returns the empty shared patch, then each
  /// shared field is set only when it changed.
  Method _rootDiffMethod(String root, List<NameTypeClassComment> fields) =>
      Method((m) {
        final patchName = '${_clean(root)}Patch';
        final sharedName =
            '${_clean(root)}${PolymorphicPatchEmitter.sharedPatchSuffix}';
        m
          ..name = 'diff'
          ..static = true
          ..returns = referType(patchName);
        m.requiredParameters.addAll([
          Parameter((p) {
            p
              ..name = 'previous'
              ..type = referType(root);
          }),
          Parameter((p) {
            p
              ..name = 'next'
              ..type = referType(root);
          }),
        ]);
        final lines = <String>[
          'if (identical(previous, next)) return $sharedName();',
        ];
        final args = <String>[];
        for (final field in fields) {
          lines.add(_diffLine(field));
          final member = _memberName(field.name);
          args.add('$member: patch_$member');
        }
        lines.add('return $sharedName(${args.join(', ')});');
        m.body = Code(lines.join('\n'));
      });

  /// `static diff(previous, next)` for a concrete or standalone patch
  /// (ISSUE-0229, arrrrny/zorphy#229).
  ///
  /// An O(1) `identical` fast path returns the canonical empty patch, then
  /// each field is recorded only when it changed, so unchanged fields stay
  /// [PatchValue.unchanged] and never reach the wire. Every field is compared
  /// by value and the whole new value is set: the polymorphic patch carries a
  /// typed [PatchValue] per field, so a nested node, a list or a map is
  /// replaced wholesale rather than as a delta — the granular delta algebra
  /// lives on the legacy legacy patch emitter surface, whose field map is untyped.
  Method _diffMethod(String entityName, List<NameTypeClassComment> fields) =>
      Method((m) {
        final patchName = '${_clean(entityName)}Patch';
        m
          ..name = 'diff'
          ..static = true
          ..returns = referType(patchName);
        m.requiredParameters.addAll([
          Parameter((p) {
            p
              ..name = 'previous'
              ..type = referType(entityName);
          }),
          Parameter((p) {
            p
              ..name = 'next'
              ..type = referType(entityName);
          }),
        ]);
        final lines = <String>[
          'if (identical(previous, next)) return $patchName();',
        ];
        final args = <String>[];
        for (final field in fields) {
          lines.add(_diffLine(field));
          final member = _memberName(field.name);
          args.add('$member: patch_$member');
        }
        lines.add('return $patchName(${args.join(', ')});');
        m.body = Code(lines.join('\n'));
      });

  /// `compose` for a concrete patch: `next`'s set fields win, this one's fill
  /// the rest. Kinds must match — merging a sibling subtype's patch, or a
  /// subtype patch into a shared one, would silently drop the other side's
  /// subtype-only fields.
  ///
  /// [parameterType] is the root patch for a hierarchy leaf (the guard then
  /// narrows it) and `ZorphyPatch<<Subtype>>` for a standalone patch, whose
  /// own type would make the guard dead code.
  Method _concreteComposeMethod(
    String root,
    List<NameTypeClassComment> fields,
    String selfName, {
    String? parameterType,
  }) => Method((m) {
    final nextType = parameterType ?? '${root}Patch';
    m
      ..name = 'compose'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'next'
            ..covariant = parameterType == null
            ..type = referType(nextType);
        }),
      );
    m.annotations.add(refer('override'));

    // `next` is statically the ROOT patch (or `ZorphyPatch<T>` for a
    // standalone patch). The type guard is what promotes it for the fields
    // below, and it is also the loud failure every concrete patch needs:
    // composing a SIBLING's patch would silently drop that sibling's fields,
    // and a shared patch composed with a SUBTYPE patch would drop the
    // subtype's own fields the same way. The guard fires for both directions,
    // so neither is a silent data loss.
    //
    // For a standalone patch the guard must run BEFORE `return next`: `next`
    // is the interface type there, so the identity-law line only type-checks
    // once the guard has promoted it.
    final guard = <String>[
      'if (next is! $selfName) {',
      '  throw ArgumentError.value(next, \'next\', '
          '\'$selfName cannot compose \${next.runtimeType}\');',
      '}',
    ];
    final lines = <String>['if (next.isEmpty) return this;'];
    if (parameterType != null) lines.addAll(guard);
    lines.add('if (isEmpty) return next;');
    if (parameterType == null) lines.addAll(guard);
    if (fields.isEmpty) {
      lines.add('return this;');
    } else {
      final args = fields.map(_composeArgument).join(', ');
      lines.add('return $selfName($args);');
    }
    m.body = Code(lines.join('\n'));
  });

  /// `invert` for a concrete patch: the prior value of every field it sets.
  ///
  /// The parameter stays ROOT-typed — it is what the contract declares, and a
  /// covariance-narrowed version would not be a valid override — while the
  /// return type narrows to the concrete patch, which IS covariant.
  Method _concreteInvertMethod(
    String root,
    List<NameTypeClassComment> fields,
    String selfName, {
    required String entityName,
    required bool guardKind,
  }) => Method((m) {
    m
      ..name = 'invert'
      ..returns = referType(selfName)
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'before'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));

    if (fields.isEmpty) {
      m.body = const Code('return this;');
      return;
    }

    // `before` is statically the ROOT; promote it to this patch's own entity
    // so subtype-only fields resolve. A wrong-element call must fail loudly.
    // The shared patch reads only root fields, so its parameter needs no
    // narrowing; a subtype patch guards the element kind so a sibling's prior
    // value is never read off a mismatched entity.
    final shared = <String>[];
    if (guardKind) {
      shared.add('if (before is! $entityName) {');
      shared.add(
        '  throw ArgumentError.value(before, \'before\', '
        '\'$selfName cannot invert \${before.runtimeType}\');',
      );
      shared.add('}');
    }
    final args = fields.map(_invertArgument).join(', ');
    m.body = Code([...shared, 'return $selfName($args);'].join('\n'));
  });

  /// `toWire` for a concrete patch: only the fields it actually sets.
  Method _concreteToWireMethod(List<NameTypeClassComment> fields) =>
      Method((m) {
        m
          ..name = 'toWire'
          ..returns = referType('Map<String, Object?>');
        m.annotations.add(refer('override'));

        if (fields.isEmpty) {
          m.body = const Code('return const {};');
          return;
        }

        final lines = <String>['final wire = <String, Object?>{};'];
        for (final field in fields) {
          if (field.ignore) continue;
          lines.add(_wireLines(field));
        }
        lines.add('return wire;');
        m.body = Code(lines.join('\n'));
      });

  Parameter _covariantTarget(String type) => Parameter((p) {
    p
      ..name = 'target'
      ..covariant = true
      ..type = referType(type);
  });

  /// `toEnvelope()` — the polymorphic envelope a concrete patch travels in.
  ///
  /// `entityType` names the ENTITY the ops belong to and `patchKind` names the
  /// discriminator a receiver dispatches on: `shared` for the hierarchy-wide
  /// patch, the subtype name for a narrowing one. The two differ on purpose —
  /// a subtype patch is still about that subtype's entity, while `shared` is
  /// the only kind that is not an entity name.
  Method _concreteToEnvelopeMethod({
    required String entityType,
    required List<NameTypeClassComment> fields,
    required String patchKind,
  }) => Method((m) {
    m
      ..name = 'toEnvelope'
      ..returns = referType('Map<String, Object?>')
      ..optionalParameters.add(
        Parameter((p) {
          p
            ..name = 'principalKey'
            ..named = true
            ..type = referType('Object?');
        }),
      );
    // The principal key is caller-supplied transport metadata: a name-only
    // patch cannot know which row it targets, and no ID edit is synthesized
    // into ops (#215).
    m.body = Code(
      'return <String, Object?>{'
      "'$_entityTypeKey': '$entityType', "
      "'$_patchKindKey': '$patchKind', "
      "'$_principalKeyKey': principalKey, "
      "'$_opsKey': toWire(),"
      '};',
    );
  });

  /// The envelope key naming the entity (or hierarchy root) type.
  static const String _entityTypeKey = 'entityType';

  /// The envelope key naming which patch class the ops belong to.
  static const String _patchKindKey = 'patchKind';

  /// The envelope key carrying a patch's own `toWire()` map.
  static const String _opsKey = 'ops';

  /// The envelope key carrying the principal key of the targeted row.
  static const String _principalKeyKey = 'principalKey';

  /// Rejects a field whose name is an envelope key: a bare `toWire()` map and
  /// an envelope share one key namespace, so such a field would be misread as
  /// metadata (#215). Refusing it at generation time keeps the wire contract
  /// unambiguous instead of failing silently at decode time.
  void _requireNoReservedFields(List<NameTypeClassComment> fields) {
    for (final field in fields) {
      final wire = _wireKey(field);
      final member = wire.startsWith('_') ? wire.substring(1) : wire;
      if (ZorphyPatchWire.reservedEnvelopeKeys.contains(member)) {
        throw ArgumentError.value(
          member,
          'fields',
          'is a reserved patch envelope key '
              '(${ZorphyPatchWire.reservedEnvelopeKeys.join(', ')}) '
              'and cannot be a patch field',
        );
      }
    }
  }

  void _requireSubtypes(List<String> subtypeNames) {
    if (subtypeNames.isEmpty) {
      throw ArgumentError.value(
        subtypeNames,
        'subtypeNames',
        'a polymorphic root patch needs at least one concrete subtype to '
            'dispatch to — a root with none can never be applied',
      );
    }
  }

  String _clean(String name) => name.replaceAll(r'$', '');

  String _memberName(String name) =>
      name.startsWith('_') ? name.substring(1) : name;

  List<String>? _typeArguments(String type) {
    final open = type.indexOf('<');
    if (open < 0) return null;
    if (!type.endsWith('>')) return null;
    final inner = type.substring(open + 1, type.length - 1);
    final args = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < inner.length; i++) {
      final char = inner[i];
      if (char == '<') depth++;
      if (char == '>') depth--;
      if (char == ',' && depth == 0) {
        args.add(inner.substring(start, i).trim());
        start = i + 1;
      }
    }
    args.add(inner.substring(start).trim());
    return args;
  }
}
