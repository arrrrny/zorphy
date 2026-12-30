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

  /// Whether [field] is a non-nullable `Set<E>` (#1462): a set field that diffs
  /// element-level through [SetPatchDelta], mirroring the keyed-list and map
  /// cases. A nullable set keeps whole-value replacement (a delta applied to a
  /// null target would throw), matching `_carriesListDelta`.
  bool _carriesSetDelta(NameTypeClassComment field) {
    final type = _concreteType(field.type).trim();
    if (type.endsWith('?') || !type.startsWith('Set<')) return false;
    final args = _typeArguments(type);
    return args != null && args.length == 1 && !args.single.endsWith('?');
  }

  bool _carriesDelta(NameTypeClassComment field) =>
      _carriesListDelta(field) ||
      _carriesMapDelta(field) ||
      _carriesSetDelta(field);

  /// The non-nullable element type of a non-nullable `Set<E>`, or `null`.
  String? _setElementType(String type) {
    final trimmed = type.trim();
    if (trimmed.endsWith('?') || !trimmed.startsWith('Set<')) return null;
    final args = _typeArguments(trimmed);
    if (args == null || args.length != 1) return null;
    return args.single.endsWith('?') ? null : args.single;
  }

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
    } else if (_carriesSetDelta(field)) {
      value =
          'PatchValue<$type>.delta('
          'SetPatchDelta.diff(previous.$member, next.$member))';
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
  /// cast to it exactly like the set value is. The carrier keeps the ROOT's
  /// declaration of [field], so the cast compares the two: it is dropped only
  /// when the narrowed type cannot narrow the carrier's own type
  /// (arrrrny/zorphy#1236, #1237).
  String _applyArgument(NameTypeClassComment field, {String? narrowedType}) {
    final name = _memberName(field.name);
    final carrierType = _concreteType(field.type);
    if (!_carriesDelta(field)) {
      final value = narrowedType == null
          ? 'this.$name.valueOrNull'
          : helpers.copyWithCarrierCast(
              'this.$name.valueOrNull',
              carrierType: carrierType,
              targetType: narrowedType,
            );
      return '$name: this.$name.isUnchanged ? target.$name : $value,';
    }
    final delta = 'this.$name.deltaOrNull!.apply(target.$name)';
    final written = narrowedType == null
        ? delta
        : helpers.copyWithCarrierCast(
            delta,
            carrierType: carrierType,
            targetType: narrowedType,
          );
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
      final encoded = _encodeValue(
        element,
        'element',
        field.enumElementTypes,
        wireTypes: field.wireElementTypes,
      );
      return '$set '
          'if (this.$name.isDelta) wire[$literal] = '
          '(this.$name.deltaOrNull! as ListPatchDelta<$element>)'
          '.mapElements((element) => $encoded).toWire();';
    }
    if (_carriesMapDelta(field)) {
      final args = _typeArguments(_concreteType(field.type))!;
      final encodedKey = _encodeValue(
        args[0],
        'key',
        field.enumElementTypes,
        wireTypes: field.wireElementTypes,
      );
      final encodedValue = _encodeValue(
        args[1],
        'value',
        field.enumElementTypes,
        wireTypes: field.wireElementTypes,
      );
      return '$set '
          'if (this.$name.isDelta) wire[$literal] = '
          '(this.$name.deltaOrNull! as MapPatchDelta<${args[0]}, ${args[1]}>)'
          '.mapEntries('
          'key: (key) => $encodedKey, '
          'value: (value) => $encodedValue)'
          '.toWireSteps();';
    }
    if (_carriesSetDelta(field)) {
      final element = _setElementType(_concreteType(field.type))!;
      final encoded = _encodeValue(
        element,
        'element',
        field.enumElementTypes,
        wireTypes: field.wireElementTypes,
      );
      // The delta wire form is the wrapped `{'ops': [...]}` object (not a bare
      // array), so it stays distinct from a whole-set replacement, which is an
      // array on the wire — the shape contract ZorphyPatchWire.setDelta reads.
      return '$set '
          'if (this.$name.isDelta) wire[$literal] = '
          '(this.$name.deltaOrNull! as SetPatchDelta<$element>)'
          '.mapElements((element) => $encoded).toWire();';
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
}
