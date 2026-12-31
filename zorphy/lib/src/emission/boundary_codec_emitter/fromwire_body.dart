/// The fromWire dispatch bodies.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension _BoundaryFromWireBody on BoundaryCodecEmitter {
  List<Code> _dispatchFromWireBody(ZorphyNodeIr node, List<String> typeParams) {
    // ASSUMPTION (explicit, by design): the dispatch switches over
    // `leavesOf(node)` — the CONCRETE leaves only. An abstract intermediate
    // node between [node] and a leaf carries no discriminator of its own in
    // the current IR, so it is never a `case`; a wire tag that would match an
    // intermediate's value falls through to the `BoundaryErr` below. This is
    // correct for the v3 IR shape (only leaves are tagged). If a future IR
    // gives intermediates their own tags, this dispatch must recurse into the
    // intermediate's own dispatch rather than enumerating only leaves.
    final key = node.discriminatorKey;
    // A generic leaf is routed only when this dispatch is itself generic: a
    // non-generic root's static has no decoders to forward to the leaf's
    // re-declared `fromWire<T>` (#1060), so it is left to the descriptor path
    // exactly as before.
    final leaves = [
      for (final leaf in BoundaryCodecEmitter.leavesOf(node))
        if ((leaf.typeParameters.isEmpty || typeParams.isNotEmpty) &&
            _canNameAt(node, leaf) &&
            (localQualNames == null ||
                localQualNames!.contains(leaf.qualifiedName)))
          leaf,
    ];
    final tags = leaves.map((leaf) => leaf.discriminatorValue).join(', ');
    final resultType = _resultType(node, typeParams);
    final body = <Code>[
      Code('final Object? tag = raw[${dartStringLiteral(key)}];'),
      Code('if (tag is String) {'),
      Code('  switch (tag) {'),
    ];
    for (final leaf in leaves) {
      body.add(Code('    case ${dartStringLiteral(leaf.discriminatorValue)}:'));
      // The leaf's own result is re-typed onto the ROOT's contract: a
      // caller holding `BoundaryOk<Notification>` must be able to own an
      // `OrderNotification` without knowing which leaf answered.
      body
        ..add(
          Code(
            // Dispatch is NOT a recursive field reference: entering a leaf
            // traverses no field, list element or map value, so it must not
            // consume structural depth. Charging it a level halved the usable
            // budget (a 40-edge tree failed `maxDepth: 64`) and made a flat
            // polymorphic payload fail `maxDepth: 0` outright.
            //
            // A generic leaf re-declares the type parameters on its static
            // `fromWire` (#1060), so the root's own decoders are forwarded
            // POSITIONALLY as its type arguments and decoder arguments. The
            // instantiated decoder type then matches exactly, with no cast.
            '      return ${leaf.cleanName}.fromWire'
            '${typeParams.isEmpty || leaf.typeParameters.isEmpty ? '' : '<${typeParams.join(', ')}>'}'
            '(raw, '
            '${typeParams.isEmpty || leaf.typeParameters.isEmpty ? '' : '${typeParams.map(_decoderName).join(', ')}, '}'
            'mode: mode, depth: depth, maxDepth: maxDepth).fold'
            '<ZorphyBoundaryResult<$resultType>>(',
          ),
        )
        ..add(Code('        (value) => BoundaryOk<$resultType>(value),'))
        ..add(
          Code(
            '        (error) => BoundaryErr<$resultType>('
            'targetType: error.targetType, violations: error.violations),',
          ),
        )
        ..add(const Code('      );'));
    }
    // A missing tag and an unknown tag share one path so a caller reads the
    // same pointer either way; the expectation names the tags that WOULD
    // have been accepted.
    body
      ..add(const Code('  }'))
      ..add(const Code('}'))
      ..add(
        Code(
          'return BoundaryErr<$resultType>('
          'targetType: ${dartStringLiteral(node.cleanName)},'
          ' violations: <FieldViolation>[FieldViolation('
          'path: ${dartStringLiteral('/$key')},'
          ' expected: ${dartStringLiteral('String (one of: $tags)')},'
          ' actual: _boundaryDescribe(tag))]);',
        ),
      );
    return body;
  }

  List<Code> _dispatchToWireBody(ZorphyNodeIr node, List<String> encoders) {
    final leaves = [
      for (final leaf in BoundaryCodecEmitter.leavesOf(node))
        if ((leaf.typeParameters.isEmpty || encoders.isNotEmpty) &&
            _canNameAt(node, leaf) &&
            (localQualNames == null ||
                localQualNames!.contains(leaf.qualifiedName)))
          leaf,
    ];
    final key = node.discriminatorKey;
    final body = <Code>[
      if (leaves.isNotEmpty)
        declareFinal('value').assign(refer('this')).statement,
    ];
    // `is` promotion, not an `as` cast: the dispatch is total and the
    // promotion is what hands the leaf's own `toWire` the call.
    // Dispatch forwards the policy UNCHANGED, exactly as the decode side does:
    // selecting a leaf traverses no field, so it must not consume a depth
    // level — and dropping `maxDepth` here would re-open the unbounded encode
    // the leaf's own guard just closed.
    final recursion = maxDepth == null
        ? 'depth: depth'
        : 'depth: depth, maxDepth: maxDepth';
    // The names THIS node emitted its own encoders under
    // ([_encoderAnchoredNames]): a dispatch node's parameter list is anchored
    // at the hierarchy root, so its local spellings may differ.
    final ownAnchored = _encoderAnchoredNames(node);
    for (final leaf in leaves) {
      // A generic leaf is tested at the ROOT's instantiation and handed the
      // root's encoders positionally (#1060). Both parameter names are
      // anchored at the hierarchy root — the NAME a leaf's overriding `toWire`
      // must keep, whatever it calls its own type parameter, and the name this
      // dispatch node emitted — while `encoders` (this node's own spellings)
      // are what instantiate the type test.
      final leafParams = _bareNames(leaf.typeParameters);
      final leafAnchored = _encoderAnchoredNames(leaf);
      final genericLeaf = encoders.isNotEmpty && leafParams.isNotEmpty;
      final typeTest = genericLeaf
          ? '${leaf.cleanName}<${encoders.join(', ')}>'
          : leaf.cleanName;
      final encoderArgs = genericLeaf
          ? ', ${[for (var i = 0; i < leafParams.length; i++) '${_encoderName(i < leafAnchored.length ? leafAnchored[i] : leafParams[i])}'
                  ': ${_encoderName(i < ownAnchored.length ? ownAnchored[i] : encoders[i])}'].join(', ')}'
          : '';
      body.add(
        Code(
          'if (value is $typeTest) '
          'return value.toWire($recursion$encoderArgs);',
        ),
      );
    }
    // The boundary is symmetric with `fromWire`: an unknown subtype (e.g. a
    // plugin extending a sealed hierarchy at runtime) is ENCODED, never thrown
    // — `toWire` keeps the same "never a thrown UnsupportedError" promise
    // `fromWire` makes. The runtime type under the discriminator key is the
    // most informative map a codec can produce for a value it cannot dispatch,
    // and `_boundaryDescribe`-style diagnostics stay on the decode side.
    body.add(
      Code(
        "return <String, Object?>{${dartStringLiteral(key)}: '\$runtimeType'};",
      ),
    );
    return body;
  }

  // ── Leaves ────────────────────────────────────────────────────────

  List<Code> _leafFromWireBody(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields,
    Set<String> known,
    List<String> typeParams,
  ) {
    final own = BoundaryCodecEmitter._fieldsFor(fields, node);
    final clean = node.cleanName;
    // A generic class's boundary result is parameterized by its type
    // parameters (`BoundaryOk<CreateParams<T>>`), so the success/error types
    // and the `fromWire` return type agree.
    final resultType = _resultType(node, typeParams);
    final paramSet = typeParams.toSet();
    final upcaster = node.migrateWire ?? migrateWire;
    final upcasterName = node.migrateWireName;
    final upcasterCall = upcasterName != null
        ? '$upcasterName(rawMap, persistedVersion)'
        : upcaster != null
        ? 'migrateWire?.call(rawMap, persistedVersion) ?? rawMap'
        : 'rawMap';
    // The `schemaVersion` envelope is a RESERVED wire key, so a type that
    // declares a field of that name must not also carry the envelope: the guard
    // would reject the field's own value (`persistedVersion > ${node.schemaVersion}`)
    // and then delete the key the field decodes from, making a round trip
    // impossible for any value but the version. The declared field wins.
    final declaresSchemaVersionField = own.any(
      (BoundaryField field) => field.wireKey == 'schemaVersion',
    );
    final body = <Code>[
      declareFinal('violations')
          .assign(literalList(<Object?>[], referType('FieldViolation')))
          .statement,
      if (!declaresSchemaVersionField)
        Code(
          'var rawMap = raw;\n'
          "final persistedVersion = rawMap['schemaVersion'] ?? 1;\n"
          'if (persistedVersion is! int) {\n'
          "  violations.add(FieldViolation(path: '/schemaVersion', "
          "expected: 'int', actual: _boundaryDescribe(persistedVersion)));\n"
          '} else if (persistedVersion > ${node.schemaVersion}) {\n'
          "  violations.add(FieldViolation(path: '/schemaVersion', "
          "expected: 'int <= ${node.schemaVersion}', "
          'actual: _boundaryDescribe(persistedVersion)));\n'
          '} else if (persistedVersion < ${node.schemaVersion}) {\n'
          '  rawMap = $upcasterCall;\n'
          '}\n'
          "if (rawMap.containsKey('schemaVersion')) {\n"
          '  rawMap = Map<String, Object?>.of(rawMap)..remove(\'schemaVersion\');\n'
          '}',
        )
      else
        declareVar('rawMap').assign(refer('raw')).statement,
      // Recursion guard (issue #384): a self-referencing tree decoded without a
      // depth bound would recurse until the isolate overflows. Bail with a
      // structured `max_depth_exceeded` violation BEFORE reading any field,
      // so a 100-level tree with `maxDepth: 64` returns a `BoundaryErr` instead
      // of crashing.
      Code(
        'if (depth > maxDepth) { return BoundaryErr<$resultType>('
        'targetType: ${dartStringLiteral(clean)}, violations: <FieldViolation>['
        'FieldViolation(path: \'\', expected: \'depth <= \$maxDepth\', '
        'actual: \'depth \$depth\', code: \'max_depth_exceeded\')]); }',
      ),
      // An intent leaf's `toWire` always stamps its own tag (IntentEmitter),
      // standalone or in a hierarchy, so a direct `fromWire` must accept only
      // that tag: a payload labelled as another command would otherwise
      // decode into this one (#1095). The dispatch root already validates the
      // tag; this closes the direct-leaf path.
      if (node.archetype == ArchetypeKind.intent)
        Code(
          'final Object? tag = rawMap[${dartStringLiteral(node.discriminatorKey)}];\n'
          'if (tag != ${dartStringLiteral(node.discriminatorValue)}) {\n'
          '  violations.add(FieldViolation('
          'path: ${dartStringLiteral('/${node.discriminatorKey}')}, '
          'expected: ${dartStringLiteral(node.discriminatorValue)}, '
          'actual: _boundaryDescribe(tag)));\n'
          '}',
        ),
    ];

    // Strict mode (issue #384): reject any key the type does not declare with
    // an `unknown_field` violation. Tolerant mode (the default) ignores
    // additive keys from a newer server schema. The declared set includes the
    // discriminator whenever the ENCODE side stamps it, since `toWire` writes
    // it and a round trip must accept it back: a leaf that sits in a hierarchy
    // (`_leafToWireBody` stamps it for `superTypes.isNotEmpty`), and EVERY
    // intent node — `IntentEmitter.toWire` stamps the discriminator
    // unconditionally, standalone or not, so excluding it here made a
    // standalone intent refuse its own wire in strict mode (zorphy#956).
    final stampsDiscriminator =
        node.superTypes.isNotEmpty || node.archetype == ArchetypeKind.intent;
    final declaredNames = <String>[
      for (final field in own)
        if (!field.ignore) field.wireKey,
      if (stampsDiscriminator) node.discriminatorKey,
    ];
    body.add(Code('if (mode == ZorphyWireMode.strict) {'));
    body.add(Code('  for (final key in rawMap.keys) {'));
    body.add(Code('    if (!${_literalSet(declaredNames)}.contains(key)) {'));
    body.add(
      Code(
        // RFC 6901: a key holding `/` or `~` must be escaped, or `a/b` reads
        // as two pointer segments and `~1` collides with `a/b` (#215's lesson
        // on the patch path, applied here).
        '      violations.add(FieldViolation('
        "path: '/\${ZorphyPatchWire.pointerToken(key)}', "
        'expected: \'a declared field\', actual: \'unknown key\', '
        'code: \'unknown_field\')); }',
      ),
    );
    body
      ..add(const Code('  }'))
      ..add(const Code('}'));

    for (final field in own) {
      if (field.ignore) {
        if (field.defaultValue == null && !field.isNullable) {
          body.add(
            refer('violations').property('add').call([
              refer('FieldViolation').call(const [], {
                'path': literalString(
                  '/${field.wireKey}',
                  raw:
                      ('/${field.wireKey}').contains(r'$') ||
                      ('/${field.wireKey}').contains(r'\'),
                ),
                'expected': literalString(
                  'an ignored field needs a constructor default or a nullable type',
                ),
                'actual': literalString('none'),
                'code': literalString('ignored_field'),
              }),
            ]).statement,
          );
        }
        continue;
      }
      body.addAll(
        _readField(
          field,
          known,
          paramSet,
          BoundaryCodecEmitter._pointerConstNamesFor(pointerConstNames, node),
        ),
      );
    }

    // Bail BEFORE construction: every local below is nullable, and the `!`
    // at the argument site is unreachable while a violation was recorded —
    // a null check, never a cast.
    body.add(
      Code(
        'if (violations.isNotEmpty) {'
        ' return BoundaryErr<$resultType>('
        'targetType: ${dartStringLiteral(clean)}, violations: violations); }',
      ),
    );
    // The declared default is evaluated by a zero-argument static, never
    // spliced here: this body's parameters and locals (`depth`, `mode`, `i`,
    // `_<field>`, …) shadow a library-level name the default may reference, so
    // `this.count = depth` (library `const depth = 5`) decoded to the
    // decoder's `depth` (0) (review finding on #1022).
    final defaultMethods = _defaultMethodNames(own);
    final arguments = own
        .map((field) {
          final local = _local(field);
          final helper = field.defaultValue == null
              ? null
              : defaultMethods[field.name]!;
          final typeArgs = [
            for (final parameter in typeParams)
              if (_mentionsName(field.baseType, parameter)) parameter,
          ];
          final call = helper == null
              ? null
              : '$helper${typeArgs.isEmpty ? '' : '<${typeArgs.join(', ')}>'}()';
          // An ignored field is never read: it takes its declared default, or
          // null (with a violation already recorded when it is non-nullable
          // and has no default).
          if (field.ignore) {
            if (call != null) return '${field.name}: $call';
            return '${field.name}: ${field.isNullable ? 'null' : 'null!'}';
          }
          if (call != null) {
            // Presence, not decoded nullness: a PRESENT null is a value (legal
            // for a nullable field, a violation for a non-nullable one, which
            // bailed above), while only an ABSENT key takes the default.
            final value = field.isNullable ? local : '$local!';
            return '${field.name}: '
                'rawMap.containsKey(${dartStringLiteral(field.wireKey)}) ? $value : $call';
          }
          return '${field.name}: ${field.isNullable ? local : '$local!'}';
        })
        .join(', ');
    body.add(
      Code(
        'return BoundaryOk<$resultType>('
        '${_constructorCall(clean, arguments)});',
      ),
    );
    return body;
  }
}
