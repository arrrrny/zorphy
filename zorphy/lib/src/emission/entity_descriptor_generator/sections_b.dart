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
