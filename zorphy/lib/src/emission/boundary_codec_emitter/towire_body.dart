/// The toWire dispatch bodies and the public wire expression.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension BoundaryToWireBody on BoundaryCodecEmitter {
  List<Code> _leafToWireBody(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields,
    Set<String> known,
    List<String> typeParams, {
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
  }) {
    final own = BoundaryCodecEmitter._fieldsFor(fields, node);
    final paramSet = typeParams.toSet();
    final clean = node.cleanName;
    final body = <Code>[];

    // The encode side of the recursion guard (issue #384): the decode guard
    // alone left `toWire` unbounded, so a 20 000-node chain still overflowed
    // on the way OUT. The emitted signature carries `maxDepth` only when the
    // emitter was built with one, so this block is absent — not dead — for
    // every pre-#384 call site.
    if (maxDepth != null) {
      final reason =
          'max_depth_exceeded: depth \$depth > maxDepth \$maxDepth '
          'while encoding $clean';
      body.add(Code("if (depth > maxDepth) { throw StateError('$reason'); }"));
    }

    // A leaf that sits in a hierarchy ALWAYS stamps its own tag, so a
    // round-trip through `toWire` dispatches back to this same leaf.
    if (node.superTypes.isNotEmpty) {
      body.add(
        declareFinal('map')
            .assign(
              literalMap(
                {
                  literalString(
                    node.discriminatorKey,
                    raw:
                        node.discriminatorKey.contains(r'$') ||
                        node.discriminatorKey.contains(r'\'),
                  ): literalString(
                    node.discriminatorValue,
                    raw:
                        node.discriminatorValue.contains(r'$') ||
                        node.discriminatorValue.contains(r'\'),
                  ),
                },
                referType('String'),
                referType('Object?'),
              ),
            )
            .statement,
      );
    } else {
      body.add(
        declareFinal('map')
            .assign(
              literalMap(
                <Object?, Object?>{},
                referType('String'),
                referType('Object?'),
              ),
            )
            .statement,
      );
    }

    // Same reservation rule as the decode side: a declared `schemaVersion`
    // field owns the key, so the envelope must not overwrite it.
    final declaresSchemaVersionField = own.any(
      (BoundaryField field) => field.wireKey == 'schemaVersion',
    );
    if (node.schemaVersion > 1 && !declaresSchemaVersionField) {
      body.add(
        refer('map')
            .index(literalString('schemaVersion'))
            .assign(literalNum(node.schemaVersion))
            .statement,
      );
    }

    for (final field in own) {
      if (field.ignore) continue;
      final type = _classify(field, known, paramSet);
      if (field.isNullable) {
        // Dart does not promote a public field after a null check, so an
        // encoding that calls a member on it (`toWire`, `toIso8601String`,
        // `toDouble`) would stay a call on the nullable type and fail to
        // compile. Bind it to a local, guard the local, encode the local.
        final local = _local(field);
        final value = _wireExpression(
          field,
          type,
          source: local,
          encoders: encoders,
          encoderNames: encoderNames,
          known: known,
          wireTypes: field.wireElementTypes,
          typeParams: paramSet,
        );
        // Read through `this`: a field named `map` would otherwise bind the
        // output `map` local declared above, feeding the map into itself and
        // losing the field's value.
        body.add(
          declareFinal(local)
              .assign(refer('this').property(field.name))
              .statement,
        );
        // `@ZorphyField(includeIfNull: false)` always omits a null key, even
        // on a defaulted field; `true` always writes an explicit null. With no
        // explicit override, a defaulted nullable field writes its null so the
        // default is not substituted on decode, and every other nullable field
        // omits null (issue #1275).
        final writeExplicitNull =
            field.includeIfNull == true ||
            (field.includeIfNull == null && field.defaultValue != null);
        if (writeExplicitNull) {
          body.add(
            Code(
              'map[${dartStringLiteral(field.wireKey)}] = '
              '$local == null ? null : $value;',
            ),
          );
        } else {
          body.add(
            Code(
              'if ($local != null) { '
              'map[${dartStringLiteral(field.wireKey)}] = $value; }',
            ),
          );
        }
      } else {
        final value = _wireExpression(
          field,
          type,
          encoders: encoders,
          encoderNames: encoderNames,
          known: known,
          wireTypes: field.wireElementTypes,
          typeParams: paramSet,
        );
        body.add(Code('map[${dartStringLiteral(field.wireKey)}] = $value;'));
      }
    }

    body.add(refer('map').returned.statement);
    return body;
  }

  /// The wire expression for [field] read from `this.<field>` — the shared
  /// encode seam for emitters that build their own `toWire` map (the intent
  /// surface), so an enum writes its NAME there exactly as it does in the
  /// generated entity codec (issue #313 review: an intent with an enum field
  /// otherwise emitted the raw `Enum` and `jsonEncode` threw).
  ///
  /// [recursion] overrides the recursion arguments a nested encode forwards —
  /// the intent digest folds the same field map into a canonical JSON value, so
  /// it passes `''` (there is no `depth` local in `intentDigest`).
  String wireExpression(
    BoundaryField field, {
    String? recursion,
    Set<String> known = const {},
    Set<String> typeParams = const {},
    List<String> encoders = const [],
    Map<String, String> encoderNames = const {},
  }) {
    final type = _classify(field, known, typeParams);
    if (!field.isNullable) {
      return _wireExpression(
        field,
        type,
        recursion: recursion,
        encoders: encoders,
        encoderNames: encoderNames,
        known: known,
        wireTypes: field.wireElementTypes,
        typeParams: typeParams,
      );
    }
    // A nullable field cannot have a member called on it without a guard, and
    // its `null` is a canonical wire value that must survive unchanged. A bare
    // `this.field == null ? … : this.field.map(…)` does NOT compile: a public
    // field is not promoted across the second read. Bind a local in an IIFE
    // (the same local promotion `_leafToWireBody` uses for entities) and render
    // the expression against it through `source`.
    final local = '_${field.name}';
    final expression = _wireExpression(
      field,
      type,
      source: local,
      recursion: recursion,
      encoders: encoders,
      encoderNames: encoderNames,
      known: known,
      wireTypes: field.wireElementTypes,
      typeParams: typeParams,
    );
    return '(() { final $local = this.${field.name}; '
        'return $local == null ? null : $expression; })()';
  }
}
