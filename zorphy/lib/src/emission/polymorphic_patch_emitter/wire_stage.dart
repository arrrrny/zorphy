/// Wire stage: the fromWire builders and the encode/decode expressions they
/// share with the diff/apply surface.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the public
/// entry points. Split from the member stage so no single file pins its shard
/// in the sharded mutation gate (#1049).
part of '../polymorphic_patch_emitter.dart';

extension _PolymorphicPatchWireStage on PolymorphicPatchEmitter {
  /// The root's `static fromWire(raw)` — dispatch on the envelope's
  /// `patchKind` (ISSUE-017).
  ///
  /// The root patch is ABSTRACT, so it can build no instance of its own: a
  /// decode reads `patchKind` and builds the concrete patch that answers to
  /// it. `shared` is the hierarchy's own [sharedPatchSuffix] class.
  ///
  /// ## Why a subtype kind decodes onto the SHARED surface
  ///
  /// A generated library gives the sealed root [emitRoot]'s patch but gives
  /// each concrete leaf its own legacy emitter patch, and that one extends
  /// `PatchBase<Leaf, Leaf$>` — NOT the root patch. So a leaf patch is not a
  /// `RootPatch`, and a root-typed `fromWire` cannot return one; the
  /// polymorphism here is real only when [emitSubtypePatch] built the leaves,
  /// which the code generator does not do (the same constraint
  /// `_sharedApplyMethod` documents: dispatch must survive a subtype patch
  /// that does not exist).
  ///
  /// A subtype envelope therefore decodes onto the SHARED surface, and every
  /// op key that surface cannot express is a `FieldViolation` at
  /// `/ops/<field>` — never a silently dropped change. A caller that wants the
  /// subtype's own patch decodes the same `ops` through that subtype's
  /// `fromWire`, which legacy emitter emits for every concrete leaf.
  ///
  /// `entityType` is validated against the WHOLE hierarchy — the root name or
  /// any subtype — because a subtype patch names its own entity, and only a
  /// name outside the hierarchy is a decode error.
  Method _rootFromWireMethod(
    String root,
    List<NameTypeClassComment> fields, {
    required List<String> subtypeNames,
  }) => Method((m) {
    final patchName = '${root}Patch';
    final sharedName = '$root${PolymorphicPatchEmitter.sharedPatchSuffix}';
    m
      ..name = 'fromWire'
      ..static = true
      ..returns = referType('ZorphyBoundaryResult<$patchName>')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'raw'
            ..type = referType('Map<String, Object?>');
        }),
      );

    final cleanSubtypes = subtypeNames.map(_clean).toList();
    final kinds = ['shared', ...cleanSubtypes].join(', ');
    // Only an EMITTED subtype kind is valid: `hierarchy` also contains the root
    // name, which no patch ever emits as a patchKind (#215).
    final subtypeList =
        'const <String>[${cleanSubtypes.map((sub) => "'$sub'").join(', ')}]';
    final hierarchy =
        "const <String>['$root'"
        '${cleanSubtypes.map((s) => ", '$s'").join()}]';
    final sharedKeys = fields.map((f) => _memberName(f.name)).toList();
    final sharedKeyList =
        'const <String>['
        '${sharedKeys.map(dartStringLiteral).join(', ')}]';

    final lines = <String>[
      'final kind = ZorphyPatchWire.patchKindOf(raw);',
      'if (kind == null) {',
      '  return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/${_PolymorphicPatchMemberStageEnvelope._patchKindKey}', "
          "expected: 'String (one of: $kinds)', "
          'actual: ZorphyPatchWire.describe(null))]);',
      '}',
      'final hierarchy = $hierarchy;',
      'final entityType = ZorphyPatchWire.entityTypeOf(raw);',
      'if (entityType != null && !hierarchy.contains(entityType)) {',
      '  return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/${_PolymorphicPatchMemberStageEnvelope._entityTypeKey}', "
          "expected: 'one of: \${hierarchy.join(', ')}', "
          'actual: ZorphyPatchWire.describe(entityType))]);',
      '}',
      "final ops = ZorphyPatchWire.opsOf(raw, '', <FieldViolation>[]);",
      'if (ops == null) {',
      '  return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/${_PolymorphicPatchMemberStageEnvelope._opsKey}', expected: 'Map<String, Object?>', "
          "actual: ZorphyPatchWire.describe(raw['${_PolymorphicPatchMemberStageEnvelope._opsKey}']))]);",
      '}',
      "if (kind == 'shared' || $subtypeList.contains(kind)) {",
      // Shared-surface decode: the shared patch IS a root patch, and it is the
      // one concrete root-typed patch a generated library always declares.
      '  final prefix = ZorphyPatchWire.opsPathOf(raw);',
      '  final decoded = $sharedName.fromWire(ops);',
      // Unknown-key validation applies to EVERY kind, including shared: the
      // old early return let a shared envelope silently discard an op it
      // could not express (#215).
      '  final sharedKeys = $sharedKeyList;',
      '  final unknown = <FieldViolation>[];',
      '  for (final key in ops.keys) {',
      '    if (!sharedKeys.contains(key)) {',
      '      unknown.add(FieldViolation('
          "path: '\$prefix/\$key', "
          "expected: 'one of: \${sharedKeys.join(', ')}', "
          'actual: ZorphyPatchWire.describe(ops[key])));',
      '    }',
      '  }',
      // Prefix decoded field violations on BOTH kinds: a subtype field error
      // used to read `/readAt` beside `/ops/itemCount` (#215).
      '  return decoded.fold<ZorphyBoundaryResult<$patchName>>(',
      '    (value) => unknown.isEmpty',
      '        ? BoundaryOk<$patchName>(value)',
      '        : BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: unknown),",
      '    (error) => BoundaryErr<$patchName>('
          'targetType: error.targetType, '
          'violations: <FieldViolation>[...ZorphyPatchWire.prefix('
          'error.violations, prefix), ...unknown]),',
      '  );',
      '}',
      'return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/${_PolymorphicPatchMemberStageEnvelope._patchKindKey}', "
          "expected: 'String (one of: $kinds)', "
          'actual: ZorphyPatchWire.describe(kind))]);',
    ];
    m.body = Code(lines.join('\n'));
  });

  /// A concrete subtype's `static fromWire(raw)` — its own ops map.
  Method _subtypeFromWireMethod(
    String subtype,
    String root,
    List<NameTypeClassComment> fields,
    Set<String> shared,
  ) => _concreteFromWire('${subtype}Patch', fields);

  /// The shared patch's `static fromWire(raw)` — the root fields' ops map.
  ///
  /// The root's `fromWire` dispatches `patchKind: 'shared'` here, so the
  /// shared patch has to be decodable on its own even though the sealed ROOT
  /// patch is what a caller usually holds.
  Method _sharedFromWireMethod(
    String root,
    List<NameTypeClassComment> fields,
  ) => _concreteFromWire(
    '$root${PolymorphicPatchEmitter.sharedPatchSuffix}',
    fields,
  );

  /// The `fromWire` body both concrete patches share.
  ///
  /// Accepts the bare `toWire()` map and the envelope's `ops` alike, so the
  /// root's dispatch and a transport that already knows the kind both reach
  /// the same decode. A field absent from the map stays
  /// [PatchValue.unchanged]; a field present but corrupt is a violation and
  /// makes the whole result an error.
  Method _concreteFromWire(
    String patchName,
    List<NameTypeClassComment> fields,
  ) => Method((m) {
    m
      ..name = 'fromWire'
      ..static = true
      ..returns = referType('ZorphyBoundaryResult<$patchName>')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'raw'
            ..type = referType('Map<String, Object?>');
        }),
      );

    final lines = <String>['final violations = <FieldViolation>[];'];
    // `ops` is only read inside the per-field loop below; a field-less patch
    // would carry it unused (an `unused_local_variable` analyze warning).
    if (fields.isNotEmpty) {
      lines.add("final ops = ZorphyPatchWire.opsOf(raw, '', violations);");
      // The per-field read paths carry the envelope prefix, so a violation on
      // an envelope decode names `/ops/<field>` while a bare `toWire()` map
      // keeps `/<field>` (#284) — the same split legacy emitter already makes.
      lines.add("final prefix = ZorphyPatchWire.opsPathOf(raw);");
    }
    for (final field in fields) {
      if (field.ignore) continue;
      final name = _memberName(field.name);
      final declaredType = _concreteType(field.type);
      lines
        ..add('PatchValue<$declaredType>? ${name}Value;')
        ..add(
          'if (ops != null && ops.containsKey('
          '${dartStringLiteral(_wireKey(field))})) {',
        )
        ..add(
          '  final Object? rawValue = ZorphyPatchWire.fieldValue('
          'ops[${dartStringLiteral(_wireKey(field))}], '
          // The path is emitted source with a REAL `\$prefix` interpolation
          // and the escaped name beside it — the prefix is a generated local,
          // not a literal segment.
          "'\$prefix/${dartStringContents(_wireKey(field))}', violations);",
        )
        ..add(
          '  ${name}Value = '
          '${_wireDecodeExpression(field, 'rawValue', nome: name)};',
        )
        ..add('}');
    }
    final args = fields
        .map((f) {
          final name = _memberName(f.name);
          final declaredType = _concreteType(f.type);
          // An ignored field never declared a `<name>Value` local (the read
          // loop skips it), so it must not reference one here: it is simply
          // unchanged.
          if (f.ignore) {
            return '$name: const PatchValue<$declaredType>.unchanged()';
          }
          return '$name: ${name}Value ?? '
              'const PatchValue<$declaredType>.unchanged()';
        })
        .join(', ');
    lines
      ..add('if (violations.isNotEmpty) {')
      ..add(
        '  return BoundaryErr<$patchName>('
        "targetType: '$patchName', violations: violations);",
      )
      ..add('}')
      ..add('return BoundaryOk<$patchName>($patchName($args));');
    m.body = Code(lines.join('\n'));
  });

  String _readValue(
    String type,
    String value,
    String path,
    Set<String> enumTypes, {
    required Set<String> wireTypes,
    Map<String, String> wireCodecs = const {},
  }) {
    if (type.endsWith('?')) {
      final bare = type.substring(0, type.length - 1).trim();
      return '($value == null ? null : '
          '${_readValue(bare, value, path, enumTypes, wireTypes: wireTypes, wireCodecs: wireCodecs)})';
    }
    if (enumTypes.contains(type)) {
      return 'ZorphyPatchWire.enumByName<$type>('
          '$type.values, $value, $path, violations)';
    }
    final args = _typeArguments(type);
    if (args != null && type.startsWith('List<') && args.length == 1) {
      final element = _readValue(
        args.single,
        'element',
        'elementPath',
        enumTypes,
        wireTypes: wireTypes,
        wireCodecs: wireCodecs,
      );
      return 'ZorphyPatchWire.listValue<${args.single}>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $element)';
    }
    if (args != null && type.startsWith('Set<') && args.length == 1) {
      final element = _readValue(
        args.single,
        'element',
        'elementPath',
        enumTypes,
        wireTypes: wireTypes,
        wireCodecs: wireCodecs,
      );
      return 'ZorphyPatchWire.listValue<${args.single}>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $element)?.toSet()';
    }
    if (args != null && type.startsWith('Map<') && args.length == 2) {
      final key = _readKeyValue(args[0], 'key', 'keyPath', enumTypes);
      final entry = _readValue(
        args[1],
        'entry',
        'entryPath',
        enumTypes,
        wireTypes: wireTypes,
        wireCodecs: wireCodecs,
      );
      return 'ZorphyPatchWire.mapValue<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $key, '
          'decodeValue: (entry, entryPath, violations) => $entry)';
    }
    // A nested Zorphy node decodes through ITS OWN boundary codec, exactly
    // like the entity decoder: the wire carries a map, never a live instance,
    // so `as<T>` would always be a violation (zorphy#1035). A wire type
    // outside the hierarchy declares the same contract (static `fromWire`
    // returning a `ZorphyBoundaryResult`, instance `toWire`), so it routes
    // identically (zorphy#1182). The nested decode's violations are re-pathed
    // under this field's pointer.
    if (nodeTypes.contains(type) || wireTypes.contains(type)) {
      // A field type that delegates its wire contract to a directly
      // implemented interface decodes through THAT codec and casts back to
      // the field type, exactly like the boundary codec (arrrrny/zorphy#1238).
      final codec = wireCodecs[type];
      return '(() { '
          'final map = ZorphyPatchWire.asObject($value, $path, violations); '
          'return map == null '
          '? null '
          ': ${codec ?? type}.fromWire(map).fold<$type?>('
          // The interface's `fromWire` is only declared to return the
          // interface, so the cast back to the field type is tolerant: a
          // rogue implementor becomes a violation, never a `TypeError`.
          '(decoded) => ${codec == null ? 'decoded' : 'ZorphyPatchWire.as<$type>(decoded, $path, violations)'}, '
          '(error) { violations.addAll('
          'ZorphyPatchWire.prefix(error.violations, $path)); '
          'return null; }); })()';
    }
    if (type == 'DateTime') {
      return 'ZorphyPatchWire.asDateTime($value, $path, violations)';
    }
    if (type == 'Duration') {
      return 'ZorphyPatchWire.asDuration($value, $path, violations)';
    }
    if (type == 'Uri') {
      return 'ZorphyPatchWire.asUri($value, $path, violations)';
    }
    if (type == 'Uint8List') {
      return 'ZorphyPatchWire.asUint8List($value, $path, violations)';
    }
    if (type == 'double') {
      return 'ZorphyPatchWire.asDouble($value, $path, violations)';
    }
    if (type == 'num') {
      return 'ZorphyPatchWire.asNum($value, $path, violations)';
    }
    // `dynamic` admits null (e.g. a `Map<String, dynamic>` value or a
    // `List<dynamic>` element may legally be null), so the boundary read must
    // not record a violation for it — pass `nullable: true` (#433).
    if (type == 'dynamic') {
      return 'ZorphyPatchWire.as<dynamic>($value, $path, violations, '
          'nullable: true)';
    }
    return 'ZorphyPatchWire.as<$type>($value, $path, violations)';
  }
}
