/// Descriptor sections: wire and key methods.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension _DescriptorSectionsB on EntityDescriptorGenerator {
  void _descriptorSectionsB(
    ClassBuilder c, {
    required ZorphyNodeIr node,
    required String name,
    required bool identity,
    required Map<String, String> pointerConsts,
    required List<String> keyFields,
    required bool singleKey,
    required List<_DescriptorField> fields,
    required List<_DescriptorField> keyDescriptors,
    required String fieldsList,
  }) {
    if (identity) {
      c.methods.add(
        Method((m) {
          m
            ..name = 'decodeKey'
            ..returns = referType(
              singleKey
                  ? 'ZorphyBoundaryResult<${keyDescriptors.single.type}>'
                  : 'ZorphyBoundaryResult<${name}Key>',
            )
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'key'
                  ..type = referType('Map<String, Object?>'),
              ),
            )
            ..body = Code(
              _decodeKeyBody(
                name,
                keyDescriptors,
                pointerConsts: pointerConsts,
              ),
            );
        }),
      );
    }

    c.methods.add(
      Method((m) {
        m
          ..name = 'fields'
          ..type = MethodType.getter
          ..returns = referType('List<ZorphyDescriptorField<$name, Object?>>')
          ..body = Code('return $fieldsList;');
      }),
    );

    // Indexes are declared on an entity root only (the resolver rejects
    // `@ZorphyIndex` elsewhere), so the value descriptor does not declare the
    // member at all.
    if (identity) {
      c.methods.add(
        Method((m) {
          m
            ..name = 'indexes'
            ..type = MethodType.getter
            ..returns = referType('List<ZorphyIndex<$name>>')
            ..body =
                (node.indexes.isEmpty
                        ? literalConstList(
                            <Object?>[],
                            referType('ZorphyIndex<$name>'),
                          )
                        : refer('${name}Indexes').property('all'))
                    .returned
                    .statement;
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'diff'
            ..returns = referType('ZorphyPatch<$name>')
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'previous'
                  ..type = referType(name),
              ),
              Parameter(
                (p) => p
                  ..name = 'next'
                  ..type = referType(name),
              ),
            ])
            ..body = _diffBody(node);
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'applyPatch'
            ..returns = referType(name)
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
              Parameter(
                (p) => p
                  ..name = 'patch'
                  ..type = referType('ZorphyPatch<$name>'),
              ),
            ])
            ..body = refer('patch')
                .property('apply')
                .call([refer('entity')])
                .returned
                .statement;
        }),
      );
    }

    c.methods.add(
      Method((m) {
        m
          ..name = 'toWire'
          ..returns = referType('Map<String, Object?>')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'entity'
                ..type = referType(name),
            ),
          )
          ..body = refer('entity')
              .property('toWire')
              .call([])
              .returned
              .statement;
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'fromWire'
          ..returns = referType('ZorphyBoundaryResult<$name>')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'raw'
                ..type = referType('Map<String, Object?>'),
            ),
          )
          ..optionalParameters.add(
            Parameter(
              (p) => p
                ..name = 'mode'
                ..named = true
                ..type = referType('ZorphyWireMode')
                ..defaultTo = const Code('ZorphyWireMode.tolerant'),
            ),
          )
          // zorphy#892: the descriptor used to decode tolerant-only, so a
          // persistence adapter holding just the descriptor could not reject
          // unknown keys. Forward the caller's policy unchanged; the entity's
          // static fromWire owns the migrateWire-then-validate ordering.
          ..body = refer(name)
              .property('fromWire')
              .call([refer('raw')], {'mode': refer('mode')})
              .returned
              .statement;
      }),
    );

    // Issue #1274: the generic seams over the patch envelope's static
    // `fromWire` and over the key digest, so a runtime holding only the
    // descriptor never names the concrete patch or entity.
    if (identity) {
      c.methods.add(
        Method((m) {
          m
            ..name = 'patchFromWire'
            ..returns = referType('ZorphyBoundaryResult<ZorphyPatch<$name>>')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'raw'
                  ..type = referType('Map<String, Object?>'),
              ),
            )
            // No wire mode: the concrete `<Name>Patch.fromWire` owns the
            // envelope's unknown-key policy (a root rejects ops it cannot
            // express; a bare patch map reads only the fields it knows), and
            // this seam decodes EXACTLY what that decoder decodes. Advertising
            // a `strict` mode here would be a no-op the caller could not tell
            // apart from the real thing. The outcome is refolded into the
            // descriptor's `ZorphyPatch<$name>` result type (a
            // `ZorphyBoundaryResult<NamePatch>` is not a
            // `ZorphyBoundaryResult<ZorphyPatch<$name>>` — the result wrapper
            // is invariant where the patch class is not).
            ..body = Code(
              'return ${name}Patch.fromWire(raw)'
              '.fold<ZorphyBoundaryResult<ZorphyPatch<$name>>>('
              '(value) => BoundaryOk<ZorphyPatch<$name>>(value), '
              '(error) => BoundaryErr<ZorphyPatch<$name>>('
              'targetType: error.targetType, '
              'violations: error.violations));',
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'keyDigestFromMap'
            ..returns = referType('ZorphyBoundaryResult<String>')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'key'
                  ..type = referType('Map<String, Object?>'),
              ),
            )
            // Validate through decodeKey (one violation shape, one pointer
            // policy), then format the DECODED key with the SAME `_keySegment`
            // chain [keyDigest] builds over the entity. Re-reading the raw map
            // would silently break the byte-for-byte parity the day decodeKey
            // normalizes a component (JSON int -> double, ISO string ->
            // DateTime): the digest would see the wire text, the entity
            // digest the normalized value.
            ..body = Code(
              'final decoded = decodeKey(key);\n'
              'return decoded.fold<ZorphyBoundaryResult<String>>(\n'
              '  (value) => BoundaryOk<String>('
              '${keyDescriptors.map((field) => "_keySegment(${dartStringLiteral(field.name)}, value${singleKey ? '' : '.${field.name}'})").join(' + ')}),\n'
              '  (error) => BoundaryErr<String>('
              'targetType: error.targetType, violations: error.violations));',
            );
        }),
      );
    }

    if (identity && singleKey) {
      c.methods.add(
        Method((m) {
          m
            ..name = 'principalKeyOf'
            ..returns = referType('Object')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
            )
            ..body = refer('entity')
                .property(keyFields.single)
                .returned
                .statement;
        }),
      );
    }
  }
}
