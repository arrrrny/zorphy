/// Descriptor sections: core constructors/methods and the compose arm.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension _DescriptorSectionsA on EntityDescriptorGenerator {
  void _descriptorSectionsA(
    ClassBuilder c, {
    required ZorphyNodeIr node,
    required String name,
    required bool identity,
    required Map<String, String> pointerConsts,
    required List<String> keyFields,
    required bool singleKey,
    required Map<String, _DescriptorField> byName,
    required List<_DescriptorField> keyDescriptors,
    required String Function(_DescriptorField field, {bool writable})
    fieldDescriptor,
  }) {
    c.constructors.add(
      Constructor((ctor) {
        ctor.name = '_';
        ctor.constant = true;
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'typeName'
          ..type = MethodType.getter
          ..returns = referType('String')
          ..body = Code("return '$name';");
      }),
    );

    // Everything below reads or writes an IDENTITY, which a @ZorphyValue
    // does not have (arrrrny/zorphy#1167): its descriptor stops at the
    // shared type-descriptor surface.
    if (!identity) return;

    c.methods.add(
      Method((m) {
        m
          ..name = 'schemaVersion'
          ..type = MethodType.getter
          ..returns = referType('int')
          ..body = Code('return ${node.schemaVersion};');
      }),
    );

    final upcasterName = node.migrateWireName;
    final migrateWireBody = upcasterName != null
        ? 'return $upcasterName;'
        : (node.migrateWire ?? migrateWire) != null
        ? 'return migrateWire;'
        : 'return null;';

    c.methods.add(
      Method((m) {
        m
          ..name = 'migrateWire'
          ..type = MethodType.getter
          ..returns = referType(
            'Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?',
          )
          ..body = Code(migrateWireBody);
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'principalKeyFields'
          ..type = MethodType.getter
          ..returns = referType('List<Field<$name, Object?>>')
          ..body = Code(
            'return ['
            '${keyDescriptors.map((field) => fieldDescriptor(field, writable: byName.containsKey(field.name))).join(', ')}'
            '];',
          );
      }),
    );

    if (singleKey) {
      c.methods.add(
        Method((m) {
          m
            ..name = 'principalKeyField'
            ..type = MethodType.getter
            ..returns = referType('Field<$name, Object?>')
            ..body = const Code('return principalKeyFields.single;');
        }),
      );
    }

    c.methods.add(
      Method((m) {
        m
          ..name = 'encodeKey'
          ..returns = referType('Map<String, Object?>')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'entity'
                ..type = referType(name),
            ),
          )
          ..body = Code(
            'return <String, Object?>{'
            '${keyFields.map((key) => '${dartStringLiteral(key)}: entity.$key').join(', ')}'
            '};',
          );
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'validateKey'
          ..returns = referType('ZorphyBoundaryResult<void>')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'entity'
                ..type = referType(name),
            ),
          )
          ..body = Code(
            _validateKeyBody(
              name,
              keyDescriptors,
              pointerConsts: pointerConsts,
            ),
          );
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'keyDigest'
          ..returns = referType('String')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'entity'
                ..type = referType(name),
            ),
          )
          ..body = Code(
            'return ${keyFields.map((key) => "_keySegment(${dartStringLiteral(key)}, entity.$key)").join(' + ')};',
          );
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = '_keySegment'
          ..static = true
          ..returns = referType('String')
          ..requiredParameters.addAll([
            Parameter(
              (p) => p
                ..name = 'field'
                ..type = referType('String'),
            ),
            Parameter(
              (p) => p
                ..name = 'value'
                ..type = referType('Object?'),
            ),
          ])
          ..body = const Code(_keySegmentBody);
      }),
    );

    // Issue #1274: digest a TYPED key — the value `decodeKey` answers and the
    // principal-key field carries — with the exact encoding [keyDigest] uses.
    // One `_keySegment` call per component, in declaration order, so the two
    // encodings agree byte-for-byte and no dummy entity is needed to reach
    // the digest.
    c.methods.add(
      Method((m) {
        m
          ..name = 'keyDigestOf'
          ..returns = referType('String')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'key'
                ..type = referType(singleKey ? 'Object' : '${name}Key'),
            ),
          )
          ..body = Code(
            singleKey
                // The parameter is `Object` because a single-key family is not
                // generic over the key type; reject a wrongly typed value the
                // way `decodeKey` does, so both digest entry points agree on
                // invalid input instead of `_keySegment`'s `toString` hashing
                // an int as if it were the String key of the same text.
                ? 'if (key is! ${keyDescriptors.single.type}) {\n'
                      '  throw ArgumentError.value(key, '
                      '${dartStringLiteral(keyDescriptors.single.name)}, '
                      '${dartStringLiteral('expected ${keyDescriptors.single.type}')});\n'
                      '}\n'
                      'return _keySegment(${dartStringLiteral(keyFields.single)}, key);'
                : 'return '
                      '${keyDescriptors.map((field) => "_keySegment(${dartStringLiteral(field.name)}, key.${field.name})").join(' + ')};',
          );
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'keyComponent'
          ..returns = referType('Object?')
          ..requiredParameters.addAll([
            Parameter(
              (p) => p
                ..name = 'entity'
                ..type = referType(name),
            ),
            Parameter(
              (p) => p
                ..name = 'field'
                ..type = referType('String'),
            ),
          ])
          ..body = Code(
            'switch (field) {\n'
            '${keyFields.map((key) => "  case ${dartStringLiteral(key)}: return entity.$key;").join('\n')}\n'
            '}\n'
            'return null;',
          );
      }),
    );
  }

  void _descriptorSectionsC(
    ClassBuilder c, {
    required String name,
    required bool identity,
    required List<_DescriptorField> fields,
  }) {
    c.methods.add(
      Method((m) {
        m
          ..name = 'fieldByPath'
          ..returns = referType('Field<$name, Object?>?')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'jsonPointer'
                ..type = refer('String'),
            ),
          )
          ..body = Code(
            "final name = jsonPointer.startsWith('/') "
            '? jsonPointer.substring(1) : jsonPointer;\n'
            'for (final field in fields) {\n'
            '  if (field.name == name) return field;\n'
            '}\n'
            'return null;',
          );
      }),
    );

    // Both operate on a `ZorphyPatch<T>`, and a @ZorphyValue has no patch.
    if (!identity) return;

    c.methods.add(
      Method((m) {
        m
          ..name = 'conflictingPaths'
          ..returns = referType('Set<String>')
          ..requiredParameters.addAll([
            Parameter(
              (p) => p
                ..name = 'a'
                ..type = referType('ZorphyPatch<$name>'),
            ),
            Parameter(
              (p) => p
                ..name = 'b'
                ..type = referType('ZorphyPatch<$name>'),
            ),
          ])
          ..body = Code(
            'final mine = a.toWire().keys.toSet();\n'
            'final theirs = b.toWire().keys.toSet();\n'
            "return <String>{for (final key in mine.intersection(theirs)) "
            "'/\$key'};",
          );
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'composePatches'
          ..returns = referType('ZorphyPatch<$name>')
          ..requiredParameters.addAll([
            Parameter(
              (p) => p
                ..name = 'base'
                ..type = referType('ZorphyPatch<$name>'),
            ),
            Parameter(
              (p) => p
                ..name = 'next'
                ..type = referType('ZorphyPatch<$name>'),
            ),
          ])
          ..body = Code('return base.compose(next);');
      }),
    );
  }
}
