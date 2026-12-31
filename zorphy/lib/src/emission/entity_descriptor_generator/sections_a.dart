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
          ..body = literalString(name).returned.statement;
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
          ..body = literalNum(node.schemaVersion).returned.statement;
      }),
    );

    final upcasterName = node.migrateWireName;
    // issue #1450: the upcaster is referenced by its qualified NAME only —
    // never a bare unbound `migrateWire` identifier. When no name is resolvable
    // (the deprecated function-tear-off form, which callers should express via
    // `migrateWireName:`) the getter yields null rather than an unbound ref.
    // The body is a single `return <expr>;` in both arms, built as a typed
    // expression (a bare `return;` has no code_builder node; a valued return
    // does via `Expression.returned`).

    c.methods.add(
      Method((m) {
        m
          ..name = 'migrateWire'
          ..type = MethodType.getter
          ..returns = referType(
            'Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?',
          )
          ..body = (upcasterName != null ? refer(upcasterName) : literalNull)
              .returned
              .statement;
      }),
    );

    c.methods.add(
      Method((m) {
        m
          ..name = 'principalKeyFields'
          ..type = MethodType.getter
          ..returns = referType('List<ZorphyDescriptorField<$name, Object?>>')
          // The elements are the `fieldDescriptor` seam's rendered text (a
          // String Function), not AST expressions, so this list literal stays
          // a raw template (#1580 residual: a String-returning seam cannot be
          // lifted into Expression nodes without changing its contract).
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
            ..returns = referType('ZorphyDescriptorField<$name, Object?>')
            ..body = refer('principalKeyFields')
                .property('single')
                .returned
                .statement;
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
          // Escaped key literals (zorphy#534): `literalString` leaves a
          // `$`-bearing key raw (`'$price'`), so build the map as a template
          // with `dartStringLiteral` — the same idiom as [keyDigestOf] below —
          // giving the key `'\$price'` and the value the field getter
          // `entity.$price`. Format matches the previous inline `literalMap`
          // (`{k: v, ...}`), so non-`$` descriptors stay byte-identical.
          ..body = Code(
            'return <String, Object?>{'
            '${keyFields.map((key) => "${dartStringLiteral(key)}: entity.$key").join(', ')}'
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
          // Escaped key literals (zorphy#534): same template idiom as
          // [keyDigestOf] — `literalString` would leave the key raw.
          ..body = Code(
            'return '
            '${keyFields.map((key) => "_keySegment(${dartStringLiteral(key)}, entity.$key)").join(' + ')}'
            ';',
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
    // encodings agree byte-for-byte and no dummy entity is needed to reach the
    // digest.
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
          // The single-key arm opens with an `is!` guard + `throw`
          // ArgumentError (no code_builder if/throw-statement nodes), so the
          // whole conditional body stays a raw template (#1580 residual).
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
          // A `switch` statement has no code_builder node (the switch
          // expression is for expression positions), so this body stays a raw
          // template (#1580 residual).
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
          ..returns = referType('ZorphyDescriptorField<$name, Object?>?')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'jsonPointer'
                ..type = refer('String'),
            ),
          )
          ..body = refer('_descriptorByPointer')
              .call([refer('jsonPointer')])
              .returned
              .statement;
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
          ..body = refer('a')
              .property('conflictingPaths')
              .call([refer('b')])
              .returned
              .statement;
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
          ..body = refer('base')
              .property('compose')
              .call([refer('next')])
              .returned
              .statement;
      }),
    );
  }
}
