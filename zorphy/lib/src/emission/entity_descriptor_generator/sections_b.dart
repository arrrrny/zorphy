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
          ..returns = referType('List<Field<$name, Object?>>')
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
            ..body = node.indexes.isEmpty
                ? Code('return const <ZorphyIndex<$name>>[];')
                : Code('return ${name}Indexes.all;');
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
            ..body = Code('return patch.apply(entity);');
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
          ..body = Code('return entity.toWire();');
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
          ..body = Code('return $name.fromWire(raw, mode: mode);');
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
            ..optionalParameters.add(
              Parameter(
                (p) => p
                  ..name = 'mode'
                  ..named = true
                  ..type = referType('ZorphyWireMode')
                  ..defaultTo = const Code('ZorphyWireMode.tolerant'),
              ),
            )
            // The envelope's unknown-key policy is stricter than either wire
            // mode by construction, so the outcome is identical in both: this
            // is exactly what `<Name>Patch.fromWire(raw)` answers, refolded
            // into the descriptor's `ZorphyPatch<$name>` result type (a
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
            // policy), then format with the SAME `_keySegment` chain
            // [keyDigest] builds over the entity — the two encodings agree
            // byte-for-byte by construction.
            ..body = Code(
              'final decoded = decodeKey(key);\n'
              'if (decoded case BoundaryErr(:final targetType, '
              ':final violations)) {\n'
              '  return BoundaryErr<String>('
              'targetType: targetType, violations: violations);\n'
              '}\n'
              'return BoundaryOk('
              '${keyDescriptors.map((field) => "_keySegment(${dartStringLiteral(field.name)}, key[${dartStringLiteral(field.name)}])").join(' + ')});',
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
            ..body = Code('return entity.${keyFields.single};');
        }),
      );
    }
  }
}
