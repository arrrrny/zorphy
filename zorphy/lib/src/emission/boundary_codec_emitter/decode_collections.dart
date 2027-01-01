/// Element-wise decode helpers for nested collections.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension _BoundaryDecodeCollections on BoundaryCodecEmitter {
  /// The named `enumByName` arguments for a collection element decode: the
  /// field's `@ZorphyField(unknownEnumValue: …)` fallback when set AND its enum
  /// type matches [enumType] (always threading the decode `mode` separately —
  /// issue #1451). Returns `''` when there is no matching fallback so the
  /// emitted call keeps the default `unknownValue`.
  String _enumByNameArgs(String? unknownEnumValue, String enumType) {
    final fallback = enumFallbackFor(unknownEnumValue, _strip(enumType));
    return fallback == null ? '' : 'unknownValue: $fallback, ';
  }

  /// The per-element decode statements shared by the list and map loops.
  ///
  /// [elementShape] is resolved by [_classify] with the hierarchy's known node
  /// names in hand, so a `List<Sibling>` recurses through the sibling's own
  /// `fromWire` rather than falling back to a plain `is` test.
  List<Code> _elementDecode({
    required String elementType,
    required _Shape elementShape,
    required String element,
    required String target,
    required String suffix,
    required String pathVar,
    required String assign,

    /// The typed form of [assign], used by the enum-element branch below (built
    /// as typed AST so it stays ratchet-clean); the fold shapes still splice the
    /// raw [assign] string.
    Expression? assignExpr,
    required Set<String> typeParams,
    Set<String> enumTypes = const {},
    Set<String> enumWireTypes = const {},
    Map<String, String> wireCodecs = const {},
    String? unknownEnumValue,
    Set<String> known = const {},
    Set<String> wireTypes = const {},
  }) {
    final variable = 'element_$suffix';
    // A nullable element (`List<T?>`) is a genuine `null` OR a `T`: the static
    // codec is named without the suffix (`T.fromWire`, never `T?.fromWire`,
    // which is not valid Dart), and the null branch below handles the null.
    final trimmedElement = elementType.trim();
    final staticElementType = trimmedElement.endsWith('?')
        ? trimmedElement.substring(0, trimmedElement.length - 1).trim()
        : trimmedElement;
    final List<Code> body;
    switch (elementShape) {
      case _Shape.typeParam:
        // A collection element that is a type parameter decodes through that
        // parameter's decoder, re-pathing its violations under the element
        // pointer — the same shape as a nested node element, but through the
        // codec parameter rather than a static `fromWire`. The recursion policy
        // travels with the call for the same reason as the scalar case.
        final paramAssign = assign
            .replaceAll(variable, 'value')
            .replaceFirst(RegExp(r';\s*$'), '');
        final decoder = _decoderName(elementType.trim());
        body = [
          Code(
            '    final $variable = '
            '_boundaryObject($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) {'),
          Code(
            '      $decoder($variable, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold'
            '((value) => $paramAssign, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $pathVar)));',
          ),
          const Code('    }'),
        ];
      case _Shape.node:
        // The decoded node is the fold's success value, NOT the raw
        // `element_$suffix` map: substitute it into the assignment and drop
        // the trailing `;` (the assign is spliced into an arrow closure, not
        // a block). Without this the list/map element decode added the raw
        // JSON map and emitted `(value) => decoded.add(element);`, which does
        // not parse.
        final codec = wireCodecs[staticElementType];
        // The interface's `fromWire` is only declared to return the
        // interface, so its answer may be a different implementor: the cast
        // back to the element type goes through the tolerant `_boundaryAs`,
        // which records a `FieldViolation` instead of throwing a `TypeError`.
        final castVar = 'cast_$suffix';
        final success = codec == null
            ? '(value) => '
                  '${assign.replaceAll(variable, 'value').replaceFirst(RegExp(r';\s*$'), '')}'
            : '(value) { '
                  'final $castVar = _boundaryAs<$staticElementType>('
                  'value, $pathVar, violations); '
                  'if ($castVar != null) { ${assign.replaceAll(variable, castVar)} } '
                  '}';
        body = [
          Code(
            '    final $variable = '
            '_boundaryObject($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) {'),
          Code(
            '      ${codec ?? staticElementType}.fromWire($variable, '
            'mode: mode, depth: depth + 1, maxDepth: maxDepth).fold'
            '($success, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $pathVar)));',
          ),
          const Code('    }'),
        ];
      case _Shape.patch:
        // A patch element decodes through the concrete `<T>Patch.fromWire`,
        // which takes no recursion arguments (issue #600).
        final patchAssign = assign
            .replaceAll(variable, 'value')
            .replaceFirst(RegExp(r';\s*$'), '');
        body = [
          Code(
            '    final $variable = '
            '_boundaryObject($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) {'),
          Code(
            '      $elementType.fromWire($variable).fold'
            '((value) => $patchAssign, '
            '(error) => violations.addAll('
            '_boundaryPrefix(error.violations, $pathVar)));',
          ),
          const Code('    }'),
        ];
      case _Shape.dateTime:
        body = [
          Code(
            '    final $variable = '
            '_boundaryDateTime($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.duration:
        body = [
          Code(
            '    final $variable = '
            'ZorphyPatchWire.asDuration($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.uint8List:
        body = [
          Code(
            '    final $variable = '
            'ZorphyPatchWire.asUint8List($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.uri:
        body = [
          Code(
            '    final $variable = '
            '_boundaryUri($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.number:
        body = [
          Code(
            '    final $variable = '
            '_boundaryDouble($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.set:
        // A nested Set element decodes through the SAME loop the field-level
        // Set decode uses: accept the wire list (or an in-memory Set), build a
        // typed `Set`, and report a duplicate through `_boundarySetAdd` under
        // strict mode. `_boundaryAs<Set<T>>` could never succeed on a JSON
        // array, so `List<Set<T>>` and friends did not round-trip (review
        // findings on #1032).
        body = _nestedSetDecode(
          elementType: elementType,
          element: element,
          pathVar: pathVar,
          suffix: suffix,
          assign: assign,
          variable: variable,
          typeParams: typeParams,
          enumTypes: enumTypes,
          enumWireTypes: enumWireTypes,
          unknownEnumValue: unknownEnumValue,
          wireCodecs: wireCodecs,
          known: known,
          wireTypes: wireTypes,
        );
      case _Shape.list:
      case _Shape.map:
      case _Shape.scalar:
        // A nested collection or a plain scalar: the reified `is` test keeps
        // the read total (a mismatch is a violation, never a cast).
        body = [
          Code(
            '    final $variable = '
            '_boundaryAs<$elementType>($element, $pathVar, violations);',
          ),
          Code('    if ($variable != null) { $assign }'),
        ];
      case _Shape.enumValue:
        // A collection element that is an enum decodes by name, mirroring the
        // scalar enum field (issue #313) — or through its own wire codec when
        // it declares one (issue #1719), which is what a keyword-escaped member
        // (`as$('as')`) needs. #1451: honor the field's
        // @ZorphyField(unknownEnumValue: …) fallback and the decode mode, so an
        // unrecognized member falls back instead of failing the whole collection.
        // #1555: the generic argument and `.values` receiver use the BARE static
        // type (`staticElementType`, trailing `?` stripped) — a nullable `T?`
        // is not a valid `T extends Enum` type argument nor a `.values`
        // receiver, so `List<T?>` / `Map<K, T?>` must not emit `T?`. For a
        // non-nullable enum the two are identical, so behavior is unchanged.
        final fallback = enumFallbackFor(
          unknownEnumValue,
          _strip(staticElementType),
        );
        final named = <String, Expression>{
          if (fallback != null) 'unknownValue': refer(fallback),
          'mode': refer('mode'),
        };
        if (enumWireTypes.contains(_stripNullable(staticElementType))) {
          // The wire-codec path passes an inline `(v) => T.fromWire(v)` parser;
          // code_builder 4.13 has no expression-closure builder, so this one
          // template stays a literal Code( (the same irreducible gap the
          // `_boundaryEnumFromWire` helper carries). The non-wire path below is
          // fully typed, so the enum ratchet keeps only that one lambda.
          body = [
            Code(
              '    final $variable = '
              '_boundaryEnumFromWire<$staticElementType>('
              '$staticElementType.values, $element, '
              '(v) => $staticElementType.fromWire(v), $pathVar, '
              'violations, '
              '${_enumByNameArgs(unknownEnumValue, staticElementType)}'
              'mode: mode);',
            ),
            Code('    if ($variable != null) { $assign }'),
          ];
        } else {
          body = [
            declareFinal(variable)
                .assign(
                  refer('ZorphyPatchWire.enumByName<$staticElementType>').call([
                    refer('$staticElementType.values'),
                    refer(element),
                    refer(pathVar),
                    refer('violations'),
                  ], named),
                )
                .statement,
            _if(refer(variable).notEqualTo(literalNull), assignExpr!.statement),
          ];
        }
    }

    // A nullable element/value type accepts a wire `null` as a genuine
    // `null`, so the entry must be KEPT, not skipped by the decode guard
    // below (#242 review — `['a', null]` used to decode to `['a']`, changing
    // an intent's digest across `fromWire(intent.toWire())`). Short-circuit
    // BEFORE calling any helper so a legitimate null records no violation;
    // a wrong-typed NON-null value still takes the decode path and reports
    // one. Non-nullable element types keep the current violation for null.
    //
    // `dynamic` is treated the same way (#284): a `Map<String, dynamic>`
    // accepts every value INCLUDING null, so `{'clear': null}` must survive a
    // wire round trip instead of being dropped by the `!= null` guard.
    final bareElementType = elementType.trim();
    final keepsNull =
        bareElementType.endsWith('?') || bareElementType == 'dynamic';
    if (!keepsNull) return body;
    return [
      Code(
        '    if ($element == null) { ${assign.replaceAll(variable, 'null')} } else {',
      ),
      ...body,
      const Code('    }'),
    ];
  }

  /// The nested `Set<T>` element decode: the shared loop of [_decodeSet],
  /// applied to an element instead of a field.
  ///
  /// The wire carries a JSON array (or an in-memory `Set`), so the element is
  /// normalized to a list, each entry decoded to `T`, and added through
  /// `_boundarySetAdd` (tolerant dedup, strict `duplicateElement`). The
  /// enclosing [assign] is re-pointed at the decoded set.
  List<Code> _nestedSetDecode({
    required String elementType,
    required String element,
    required String pathVar,
    required String suffix,
    required String assign,
    required String variable,
    required Set<String> typeParams,
    required Set<String> enumTypes,
    Set<String> enumWireTypes = const {},
    Map<String, String> wireCodecs = const {},
    Set<String> known = const {},
    Set<String> wireTypes = const {},
    String? unknownEnumValue,
  }) {
    final trimmed = _strip(elementType);
    final bare = trimmed.endsWith('?')
        ? trimmed.substring(0, trimmed.length - 1).trim()
        : trimmed;
    final inner = bare.startsWith('Set<') && bare.endsWith('>')
        ? _strip(bare.substring(4, bare.length - 1))
        : 'Object?';
    final nullable = inner.endsWith('?');
    // #1554: the bare (non-nullable) inner, used to look up a node's wire
    // codec; a nested Set<Child> element decodes through the child codec, not a
    // reified cast.
    final staticInner = inner.endsWith('?')
        ? inner.substring(0, inner.length - 1).trim()
        : inner;
    // The enumByName type argument and `.values` must use the BARE enum type
    // (not the nullable `MyEnum?` — `E extends Enum` can't be nullable), so
    // the nullable arm null-short-circuits and decodes the bare enum by name.
    final enumBare = inner.endsWith('?')
        ? inner.substring(0, inner.length - 1).trim()
        : inner;
    // #1451: classify the BARE inner as an enum so a NULLABLE enum element
    // (`MyEnum?`) takes the enum path (the nullable arm below) instead of
    // falling through to a reified `_boundaryAs<MyEnum?>` that fails on a JSON
    // string. Non-enums keep the original shape classification.
    final shape = enumTypes.contains(enumBare)
        ? _Shape.enumValue
        : _shapeOfType(
            inner,
            // #1554: use the field's real known/wireTypes (threaded from the
            // decode classification) so a nested Set<Child>/Set<T> element
            // classifies as a node/typeParam instead of falling through to a
            // reified cast. wireCodecs.keys alone lacks plain value nodes.
            known: known,
            typeParams: typeParams,
            enumTypes: enumTypes,
            wireTypes: wireTypes,
          );
    final listVar = 'nestedList_$suffix';
    final sourceVar = 'nestedSource_$suffix';
    final setVar = 'nestedSet_$suffix';
    final indexVar = 'nestedIndex_$suffix';
    final pathVarI = 'nestedPath_$suffix';
    final valueVar = 'nestedValue_$suffix';
    final raw = '$listVar[$indexVar]';
    // #1554 decoder parity: a nested Set whose element is a NODE / PATCH / TYPE
    // PARAMETER must decode through that element's codec/fold (object-bound and
    // re-pathed), not the reified `_boundaryAs<inner>` cast below — which fails
    // on a JSON map. Mirrors the _Shape.node/patch/typeParam cases in
    // [_elementDecode]; without this List<Set<Child>>/List<Set<T>> could not
    // round-trip even with the encoder fixed.
    final nodeCodec = _Shape.node == shape
        ? (wireCodecs[staticInner] ?? staticInner)
        : null;
    final typeParamDecoder = _Shape.typeParam == shape
        ? _decoderName(inner)
        : null;
    final nestedObj = 'nestedObj_$suffix';
    String? nodeExpr;
    String? patchExpr;
    String? typeParamExpr;
    if (nodeCodec != null) {
      nodeExpr =
          '(() { final $nestedObj = '
          '_boundaryObject($raw, $pathVarI, violations); '
          'return $nestedObj == null ? null : '
          '$nodeCodec.fromWire($nestedObj, mode: mode, depth: depth + 1, '
          'maxDepth: maxDepth)'
          '.fold((nValue) => nValue, (nErr) { '
          'violations.addAll(_boundaryPrefix(nErr.violations, $pathVarI)); '
          'return null; }); })()';
    }
    if (shape == _Shape.patch) {
      patchExpr =
          '(() { final $nestedObj = '
          '_boundaryObject($raw, $pathVarI, violations); '
          'return $nestedObj == null ? null : $staticInner.fromWire($nestedObj)'
          '.fold((nValue) => nValue, (nErr) { '
          'violations.addAll(_boundaryPrefix(nErr.violations, $pathVarI)); '
          'return null; }); })()';
    }
    if (typeParamDecoder != null) {
      typeParamExpr =
          '(() { final $nestedObj = '
          '_boundaryObject($raw, $pathVarI, violations); '
          'return $nestedObj == null ? null : '
          '$typeParamDecoder($nestedObj, mode: mode, depth: depth + 1, '
          'maxDepth: maxDepth)'
          '.fold((nValue) => nValue, (nErr) { '
          'violations.addAll(_boundaryPrefix(nErr.violations, $pathVarI)); '
          'return null; }); })()';
    }
    // A nested enum element resolves through its own wire codec when it
    // declares one (issue #1719), else by name (issue #313).
    final nestedEnumWire = enumWireTypes.contains(_stripNullable(enumBare));
    final nestedEnumParse = '(v) => $enumBare.fromWire(v)';
    final nestedEnumArgs =
        '${_enumByNameArgs(unknownEnumValue, enumBare)}mode: mode';
    final nestedEnumRead = nestedEnumWire
        ? '_boundaryEnumFromWire<$enumBare>($enumBare.values, '
              '$raw, $nestedEnumParse, $pathVarI, violations, $nestedEnumArgs)'
        : 'ZorphyPatchWire.enumByName<$enumBare>('
              '$enumBare.values, $raw, $pathVarI, violations, $nestedEnumArgs)';

    final decode = switch (shape) {
      // #1451: a NULLABLE enum element decodes by NAME too (not only when
      // non-nullable) — a JSON string must resolve, and a genuine null stays
      // null instead of falling through to a reified `as` that fails.
      _Shape.enumValue when nullable => '$raw == null ? null : $nestedEnumRead',
      _Shape.enumValue => nestedEnumRead,
      _Shape.dateTime => '_boundaryDateTime($raw, $pathVarI, violations)',
      _Shape.duration =>
        'ZorphyPatchWire.asDuration($raw, $pathVarI, violations)',
      _Shape.uint8List =>
        'ZorphyPatchWire.asUint8List($raw, $pathVarI, violations)',
      _Shape.uri => '_boundaryUri($raw, $pathVarI, violations)',
      _Shape.number => '_boundaryDouble($raw, $pathVarI, violations)',
      _Shape.node =>
        nodeExpr ?? '_boundaryAs<$inner>($raw, $pathVarI, violations)',
      _Shape.patch =>
        patchExpr ?? '_boundaryAs<$inner>($raw, $pathVarI, violations)',
      _Shape.typeParam =>
        typeParamExpr ?? '_boundaryAs<$inner>($raw, $pathVarI, violations)',
      _ => '_boundaryAs<$inner>($raw, $pathVarI, violations)',
    };
    final add =
        '_boundarySetAdd($setVar, $valueVar, $pathVarI, violations, '
        'mode == ZorphyWireMode.strict);';
    return [
      // An in-memory Set is accepted too: `fromWire` may be handed an
      // already-decoded value, and the field-level loop only ever sees lists.
      // The source is bound to a local first: `element` is an arbitrary
      // expression (a list index), and `is Set` does not promote one.
      Code('    final $sourceVar = $element;'),
      Code(
        '    final $listVar = $sourceVar is Set '
        '? List<Object?>.of($sourceVar, growable: false) '
        ': _boundaryList($sourceVar, $pathVar, violations);',
      ),
      Code('    if ($listVar != null) {'),
      Code('      final $setVar = <$inner>{};'),
      Code(
        '      for (var $indexVar = 0; '
        '$indexVar < $listVar.length; $indexVar++) {',
      ),
      Code("        final $pathVarI = $pathVar + '[\$$indexVar]';"),
      Code('        final $valueVar = $decode;'),
      if (nullable)
        Code('        if ($raw == null || $valueVar != null) { $add }')
      else
        Code('        if ($valueVar != null) { $add }'),
      const Code('      }'),
      Code('      ${assign.replaceAll(variable, setVar)}'),
      const Code('    }'),
    ];
  }
}
