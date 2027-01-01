/// Decode expressions for scalars and collections.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension _BoundaryDecode on BoundaryCodecEmitter {
  /// The decode expression (no trailing `;`) for a simple-shape field.
  String _simpleDecodeExpr(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String path,
  ) {
    final base = field.baseType;
    switch (type.shape) {
      case _Shape.dateTime:
        return '_boundaryDateTime($rawVar, $path, violations)';
      case _Shape.duration:
        return 'ZorphyPatchWire.asDuration($rawVar, $path, violations)';
      case _Shape.uint8List:
        return 'ZorphyPatchWire.asUint8List($rawVar, $path, violations)';
      case _Shape.uri:
        return '_boundaryUri($rawVar, $path, violations)';
      case _Shape.number:
        return '_boundaryDouble($rawVar, $path, violations)';
      case _Shape.scalar:
        return '_boundaryAs<$base>($rawVar, $path, violations)';
      case _Shape.enumValue:
        // An enum with its own wire codec (`fromWire(String)` + `toWire()`,
        // issue #1719) decodes through it; a keyword-escaped member such as
        // `as$('as')` resolves its wire `"as"` where a name lookup would fail.
        // Otherwise decode by NAME (mirrors the patch wire path), recording a
        // `FieldViolation` at the field pointer when no constant matches —
        // unless `@ZorphyField(unknownEnumValue: …)` supplied a fallback, which
        // resolves unrecognized names in tolerant mode without failing the
        // whole object (issue #1275).
        final fallback = enumFallbackFor(field.unknownEnumValue, _strip(base));
        if (field.enumWireTypes.contains(_stripNullable(base))) {
          final parse = '(v) => $base.fromWire(v)';
          return fallback == null
              ? '_boundaryEnumFromWire<$base>($base.values, $rawVar, $parse, $path, '
                    'violations, mode: mode)'
              : '_boundaryEnumFromWire<$base>($base.values, $rawVar, $parse, $path, '
                    'violations, unknownValue: $fallback, mode: mode)';
        }
        return fallback == null
            ? 'ZorphyPatchWire.enumByName<$base>('
                  '$base.values, $rawVar, $path, violations)'
            : 'ZorphyPatchWire.enumByName<$base>('
                  '$base.values, $rawVar, $path, violations, '
                  'unknownValue: $fallback, mode: mode)';
      case _Shape.typeParam:
      case _Shape.node:
      case _Shape.patch:
      case _Shape.list:
      case _Shape.map:
      case _Shape.set:
        throw StateError('not a simple shape: ${type.shape}');
    }
  }

  /// The assignment statements that decode [rawVar] into [local].
  List<Code> _decode(
    BoundaryField field,
    Set<String> known,
    Set<String> typeParams,
    String rawVar,
    String local,
    String path,
  ) {
    final base = field.baseType;
    final type = _classify(field, known, typeParams);

    switch (type.shape) {
      case _Shape.dateTime:
      case _Shape.duration:
      case _Shape.uint8List:
      case _Shape.uri:
      case _Shape.number:
      case _Shape.scalar:
      case _Shape.enumValue:
        return [
          Code('$local = ${_simpleDecodeExpr(field, type, rawVar, path)};'),
        ];

      case _Shape.typeParam:
        // A field that mentions a type parameter decodes through that
        // parameter's decoder, which consumes the field's raw map and whose
        // violations merge under the field pointer. The recursion policy is
        // FORWARDED, never re-applied: the decoder is the caller's function
        // and the only place that knows how to reach the type argument's own
        // `fromWire`, so dropping `mode`/`depth`/`maxDepth` here is what let a
        // recursive generic codec re-enter at depth 0 in tolerant mode.
        final decoder = _decoderName(type.inner);
        return [
          Code(
            'final map_${field.name} = '
            '_boundaryObject($rawVar, $path, violations);',
          ),
          Code('if (map_${field.name} != null) {'),
          Code(
            '  $decoder(map_${field.name}, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold('
            '(value) { $local = value; }, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $path)));',
          ),
          const Code('}'),
        ];

      case _Shape.node:
        // A field type that delegates its wire contract to a directly
        // implemented interface decodes through THAT codec and casts back:
        // the interface's `fromWire` owns a wire form the type's own codec
        // rejects (a GraphQL union's `__typename` adapter over the native
        // `kind` codec, arrrrny/zorphy#1238), and the cast restores the
        // field's declared type so the sealed root stays assignable.
        // The interface's `fromWire` is only declared to return the interface,
        // so its answer may be a different implementor: the cast back to the
        // field's sealed type goes through the tolerant `_boundaryAs`, which
        // records a `FieldViolation` instead of throwing a `TypeError`.
        final codec = field.wireInterfaceCodecs[base];
        final decoded = codec == null
            ? 'value'
            : '_boundaryAs<$base>(value, $path, violations)';
        return [
          Code(
            'final map_${field.name} = '
            '_boundaryObject($rawVar, $path, violations);',
          ),
          Code('if (map_${field.name} != null) {'),
          Code(
            '  ${codec ?? base}.fromWire(map_${field.name}, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold('
            '(value) { $local = $decoded; }, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $path)));',
          ),
          const Code('}'),
        ];

      case _Shape.patch:
        // A patch's `fromWire(raw)` decodes its OWN ops map and takes no
        // recursion arguments (issue #600); the concrete `<T>Patch` is named
        // statically so no hierarchy lookup is needed.
        return [
          Code(
            'final map_${field.name} = '
            '_boundaryObject($rawVar, $path, violations);',
          ),
          Code('if (map_${field.name} != null) {'),
          Code(
            '  ${type.inner}.fromWire(map_${field.name}).fold('
            '(value) { $local = value; }, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $path)));',
          ),
          const Code('}'),
        ];

      case _Shape.list:
        return _decodeList(field, type, rawVar, local, path, known, typeParams);

      case _Shape.map:
        return _decodeMap(field, type, rawVar, local, path, known, typeParams);

      case _Shape.set:
        return _decodeSet(field, type, rawVar, local, path, known, typeParams);
    }
  }

  List<Code> _decodeList(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String local,
    String path,
    Set<String> known,
    Set<String> typeParams,
  ) {
    final elementType = type.inner;
    final suffix = field.name;
    final body = <Code>[
      Code('final list_$suffix = _boundaryList($rawVar, $path, violations);'),
      Code('if (list_$suffix != null) {'),
      Code('  final decoded_$suffix = <$elementType>[];'),
      Code('  for (var i = 0; i < list_$suffix.length; i++) {'),
      // The pointer the issue's acceptance example pins: `/children[1]/…`.
      Code("    final path_$suffix = $path + '[\$i]';"),
    ];
    body.addAll(
      _elementDecode(
        elementType: elementType,
        elementShape: type.elementShape,
        element: 'list_$suffix[i]',
        target: 'decoded_$suffix',
        suffix: suffix,
        pathVar: 'path_$suffix',
        assign: 'decoded_$suffix.add(element_$suffix);',
        assignExpr: refer('decoded_$suffix')
            .property('add')
            .call([refer('element_$suffix')]),
        typeParams: typeParams,
        enumTypes: field.enumElementTypes,
        enumWireTypes: field.enumWireTypes,
        wireCodecs: field.wireInterfaceCodecs,
        unknownEnumValue: field.unknownEnumValue,
        known: known,
        wireTypes: field.wireElementTypes,
      ),
    );
    body
      ..add(const Code('  }'))
      ..add(Code('  $local = decoded_$suffix;'))
      ..add(const Code('}'));
    return body;
  }

  /// The `Set<T>` decode: the wire is the same JSON array a `List<T>` uses, so
  /// the element loop is shared; the difference is the target literal
  /// (`<T>{}`) and the add, which goes through `_boundarySetAdd` so a duplicate
  /// wire element is a named `duplicateElement` violation under strict mode
  /// instead of a silent cardinality loss (issue #1024).
  List<Code> _decodeSet(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String local,
    String path,
    Set<String> known,
    Set<String> typeParams,
  ) {
    final elementType = type.inner;
    final suffix = field.name;
    final body = <Code>[
      Code('final list_$suffix = _boundaryList($rawVar, $path, violations);'),
      Code('if (list_$suffix != null) {'),
      Code('  final decoded_$suffix = <$elementType>{};'),
      Code('  for (var i = 0; i < list_$suffix.length; i++) {'),
      Code("    final path_$suffix = $path + '[\$i]';"),
    ];
    body.addAll(
      _elementDecode(
        elementType: elementType,
        elementShape: type.elementShape,
        element: 'list_$suffix[i]',
        target: 'decoded_$suffix',
        suffix: suffix,
        pathVar: 'path_$suffix',
        assign:
            '_boundarySetAdd(decoded_$suffix, element_$suffix, '
            'path_$suffix, violations, mode == ZorphyWireMode.strict);',
        assignExpr: refer('_boundarySetAdd').call([
          refer('decoded_$suffix'),
          refer('element_$suffix'),
          refer('path_$suffix'),
          refer('violations'),
          refer('mode').equalTo(refer('ZorphyWireMode.strict')),
        ]),
        typeParams: typeParams,
        enumTypes: field.enumElementTypes,
        enumWireTypes: field.enumWireTypes,
        wireCodecs: field.wireInterfaceCodecs,
        unknownEnumValue: field.unknownEnumValue,
        known: known,
        wireTypes: field.wireElementTypes,
      ),
    );
    body
      ..add(const Code('  }'))
      ..add(Code('  $local = decoded_$suffix;'))
      ..add(const Code('}'));
    return body;
  }

  List<Code> _decodeMap(
    BoundaryField field,
    _FieldType type,
    String rawVar,
    String local,
    String path,
    Set<String> known,
    Set<String> typeParams,
  ) {
    final valueType = type.inner;
    final suffix = field.name;
    final keyType = type.keyType;
    final keyNullable = keyType.endsWith('?');
    final bareKey = keyNullable
        ? keyType.substring(0, keyType.length - 1).trim()
        : keyType;
    final enumKey = field.enumElementTypes.contains(bareKey);
    final enumKeyWire =
        enumKey && field.enumWireTypes.contains(_stripNullable(bareKey));
    final keyFallback = enumFallbackFor(
      field.unknownEnumValue,
      _strip(bareKey),
    );
    // A non-String key type comes back from a JSON transport as a String
    // (`{1: 'a'}` encodes as `{'1': 'a'}`), so the key is decoded back through
    // `ZorphyPatchWire.mapKey` instead of being trusted as a String. An enum
    // key resolves by NAME against its values list — or through its own wire
    // codec when it declares one (issue #1719), which is what a keyword-escaped
    // member (`as$('as')`) needs to rebuild as a key.
    final nonStringKey = keyType != 'String';
    final keyVar = 'key_$suffix';
    // The enum key read: through the enum's own wire codec when it declares one
    // (issue #1719), else by name; the nullable arm null-short-circuits first.
    String enumKeyRead() {
      final read = enumKeyWire
          ? '_boundaryEnumFromWire<$bareKey>($bareKey.values, '
                'entry.key, (v) => $bareKey.fromWire(v), path_$suffix, '
                'violations, unknownValue: ${keyFallback ?? 'null'}, '
                'mode: mode)'
          : 'ZorphyPatchWire.enumByName<$bareKey>('
                '$bareKey.values, entry.key, path_$suffix, violations, '
                'unknownValue: ${keyFallback ?? 'null'}, '
                'mode: mode)';
      return keyNullable ? 'entry.key == null ? null : $read' : read;
    }

    final keyRead = enumKey
        ? enumKeyRead()
        : 'ZorphyPatchWire.mapKey<$keyType>('
              'entry.key, path_$suffix, violations)';
    final body = <Code>[
      Code(
        nonStringKey
            ? 'final map_$suffix = _boundaryEntries($rawVar, $path, violations);'
            : 'final map_$suffix = _boundaryObject($rawVar, $path, violations);',
      ),
      Code('if (map_$suffix != null) {'),
      Code(
        '  final decoded_$suffix = '
        '<${nonStringKey ? type.keyType : 'String'}, $valueType>{};',
      ),
      Code('  for (final entry in map_$suffix.entries) {'),
      Code(
        "    final path_$suffix = $path + '/' + "
        'ZorphyPatchWire.pointerToken(entry.key);',
      ),
      if (nonStringKey) Code('    final $keyVar = $keyRead;'),
      if (nonStringKey) Code('    if ($keyVar != null) {'),
    ];
    body.addAll(
      _elementDecode(
        elementType: valueType,
        elementShape: type.elementShape,
        element: 'map_$suffix[entry.key]',
        target: 'decoded_$suffix',
        suffix: suffix,
        pathVar: 'path_$suffix',
        assign: nonStringKey
            ? 'decoded_$suffix[$keyVar] = element_$suffix;'
            : 'decoded_$suffix[entry.key] = element_$suffix;',
        assignExpr: nonStringKey
            ? refer('decoded_$suffix')
                  .index(refer(keyVar))
                  .assign(refer('element_$suffix'))
            : refer('decoded_$suffix')
                  .index(refer('entry').property('key'))
                  .assign(refer('element_$suffix')),
        typeParams: typeParams,
        enumTypes: field.enumElementTypes,
        enumWireTypes: field.enumWireTypes,
        wireCodecs: field.wireInterfaceCodecs,
        unknownEnumValue: field.unknownEnumValue,
        known: known,
        wireTypes: field.wireElementTypes,
      ),
    );
    body.addAll([
      if (nonStringKey) const Code('    }'),
      const Code('  }'),
      Code('  $local = decoded_$suffix;'),
      const Code('}'),
    ]);
    return body;
  }
}
