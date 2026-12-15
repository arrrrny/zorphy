part of '../intent_emitter.dart';

extension _IntentClassMembers on IntentEmitter {
  /// `static ZorphyBoundaryResult<InspectProductIntent> fromWire(Map<String, Object?> raw);`
  ///
  /// A dispatch node (a sealed root or an abstract intermediate) resolves
  /// `raw[discriminatorKey]` against the concrete leaves below it and
  /// re-types the leaf's result onto the root's contract; a leaf validates
  /// every payload field with `is` tests that record a `FieldViolation`
  /// instead of throwing, then constructs once no violation remains. A
  /// validated decode preserves the leaf's own `intentName`/`replaySafe`/
  /// `intentDigest` — those getters read the leaf's own annotation decisions,
  /// which the constructor restores exactly (#232).
  Method _fromWireMethod(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    return _codec.fromWire(node, {
      node.className: [for (final field in payload) _boundaryField(field)],
    }, additionalNodes: _knownNodes);
  }

  /// The codec-facing shape of an intent payload field. The SAME conversion
  /// feeds decode and encode so an enum field is classified identically on
  /// both sides of the wire.
  BoundaryField _boundaryField(ZorphyFieldIr field) => BoundaryField(
    name: field.name,
    type: field.emitsQuestionMark ? '${field.type}?' : field.type,
    isEnum: field.isEnum,
    enumElementTypes: field.enumElementTypes,
    wireElementTypes: field.wireElementTypes,
    wireName: field.wireName,
    ignore: field.isIgnored,
  );

  /// `InspectProductIntent({required this.productId, this.note});`
  ///
  /// A non-nullable field is `required`: an intent missing a non-null field
  /// would hash a fabricated `null` into a valid-looking digest. A NULLABLE
  /// field stays optional — `null` is itself a canonical form that
  /// `ZorphyIntentDigest` hashes as `"note":null`, so forcing `note: null` at
  /// every call site would only be noise.
  Constructor _constructor(List<ZorphyFieldIr> payload) {
    return Constructor((k) {
      for (final field in payload) {
        // A named parameter is an OPTIONAL parameter carrying `required`:
        // code_builder emits `requiredParameters` positionally whatever
        // `named` says, so a required named field lives in the optional list.
        k.optionalParameters.add(
          Parameter((p) {
            p
              ..name = field.name
              ..named = true
              ..required = !field.isNullable
              ..toThis = true;
          }),
        );
      }
    });
  }

  /// The node's declared identity name (zorphy#844): `@ZorphyIntent(name:)`, or
  /// the generated class name when the annotation sets none.
  ///
  /// The class name is the default because it is what
  /// `runtimeType.toString()` produced on the identity path before the
  /// descriptor existed, so a persisted intent name stays resolvable. It is NOT
  /// [ZorphyNodeIr.discriminatorValue]: that is the polymorphic dispatch tag,
  /// which stays snake_case whatever the class is called.
  String _intentName(ZorphyNodeIr node) => node.intentName ?? node.cleanName;

  /// `String get intentName => 'InspectProductIntent';`
  Method _intentNameGetter(ZorphyNodeIr node) {
    return Method((m) {
      m
        ..name = 'intentName'
        ..type = MethodType.getter
        ..returns = refer('String')
        ..body = literalString(_intentName(node), raw: true).code;
    });
  }

  /// `bool get replaySafe => true;` — the node's OWN resolved decision, so a
  /// leaf that overrides the sealed root's baseline says so in its own class.
  Method _replaySafeGetter(ZorphyNodeIr node) {
    return Method((m) {
      m
        ..name = 'replaySafe'
        ..type = MethodType.getter
        ..returns = refer('bool')
        ..body = literalBool(node.replaySafe ?? false).code;
    });
  }

  /// `Map<String, Object?> toWire() => {...};`
  ///
  /// The leaf's whole payload plus the wire name, because a receiver that only
  /// got the fields could not tell an `inspect_product` from a
  /// `delete_product` carrying the same `productId`. The discriminator is
  /// guaranteed not to collide with a payload field name by the resolver
  /// (ZORPHY_E005).
  Method _toWireMethod(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    return Method((m) {
      m
        ..name = 'toWire'
        ..returns = refer('Map<String, Object?>')
        // An intent can be an ENTITY's field (#232), so the entity encodes it
        // through this member and both signatures must carry the same recursion
        // bound (issue #384). The guard mirrors the entity codec's.
        ..optionalParameters.addAll([
          Parameter((p) {
            p
              ..name = 'depth'
              ..named = true
              ..type = refer('int')
              ..defaultTo = const Code('0');
          }),
          Parameter((p) {
            p
              ..name = 'maxDepth'
              ..named = true
              ..type = refer('int')
              ..defaultTo = const Code('64');
          }),
        ])
        ..body = Block.of([
          Code(_depthGuard),
          Code(
            'return <String, Object?>{'
            '${dartStringLiteral(node.discriminatorKey)}: '
            '${dartStringLiteral(node.discriminatorValue)}'
            '${_payloadEntries(payload)}};',
          ),
        ]);
    });
  }

  /// `String intentDigest() => ZorphyIntentDigest.compute(intentName, {...});`
  ///
  /// The field map matches [toWireMethod] minus the wire name: the digest is
  /// taken over the intent's MEANING (`ZorphyIntentDigest` folds `intentName`
  /// in itself), so the discriminator key cannot change a digest by being
  /// renamed.
  Method _intentDigestMethod(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    return Method((m) {
      m
        ..name = 'intentDigest'
        ..returns = refer('String')
        ..body = refer('ZorphyIntentDigest').property('compute').call([
          refer('intentName'),
          // The digest must match `toWire()` field-for-field (its contract
          // above). Reading the raw Enum instance throws in
          // `ZorphyIntentDigest._canonicalJson`, so enum fields go through the
          // SAME encode seam as toWire — names on both sides (issue #313).
          // The key is routed through `dartStringLiteral` (not `literalMap`,
          // which splices a `$`-bearing name raw) so the digest map matches
          // the toWire payload's escaping (zorphy#534).
          CodeExpression(Code(_digestEntries(payload))),
        ]).code;
    });
  }
}
