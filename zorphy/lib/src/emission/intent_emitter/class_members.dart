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
    wireInterfaceCodecs: field.wireInterfaceCodecs,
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
  ///
  /// A declared collection field is DEFENSIVELY COPIED into an unmodifiable
  /// one (#1280), exactly as every other archetype's constructor does: an
  /// intent is a durable task's identity (`intentDigest()` re-reads its
  /// fields), so aliasing the caller's map/list let a mutation after
  /// construction silently re-key the task mid-run. A nullable collection
  /// keeps an explicit `null`; a scalar field keeps its field formal.
  Constructor _constructor(List<ZorphyFieldIr> payload) {
    return Constructor((k) {
      for (final field in payload) {
        // A named parameter is an OPTIONAL parameter carrying `required`:
        // code_builder emits `requiredParameters` positionally whatever
        // `named` says, so a required named field lives in the optional list.
        final snapshot = _intentCollectionSnapshot(field);
        k.optionalParameters.add(
          Parameter((p) {
            p
              ..name = field.name
              ..named = true
              ..required = !field.isNullable;
            if (snapshot == null) {
              p.toThis = true;
            } else {
              // A collection is taken as a plain parameter so the initializer
              // list below can replace it with the snapshot.
              p.type = refer(_dartType(field));
            }
          }),
        );
        if (snapshot == null) continue;
        final name = field.name;
        k.initializers.add(
          Code(
            field.isNullable
                ? '$name = $name == null ? null : $snapshot($name)'
                : '$name = $snapshot($name)',
          ),
        );
      }
    });
  }

  /// The snapshot expression for a declared collection field
  /// (`List<String>.unmodifiable`, `Map<String, int>.unmodifiable`, …), or
  /// `null` when [field] is not a `List`/`Set`/`Map`.
  ///
  /// The same policy `polymorphic_class_emitter/class_field_helpers.dart`
  /// applies to every other archetype's `fromTrusted` (#1040, #1137): the outer
  /// nullable suffix is dropped (an inner `?` belongs to the element type and
  /// must survive), the element arguments are kept verbatim, and the
  /// `$`-prefix is already lowered by [_dartType]. An intent has its own
  /// constructor seam, so it restates the rule rather than reaching into the
  /// other emitter's private helper.
  String? _intentCollectionSnapshot(ZorphyFieldIr field) {
    final bare = _stripQuestionMark(_dartType(field)).trim();
    if (bare.startsWith('List<') && bare.endsWith('>')) {
      return '$bare.unmodifiable';
    }
    if (bare.startsWith('Set<') && bare.endsWith('>')) {
      return '$bare.unmodifiable';
    }
    if (bare.startsWith('Map<') && bare.endsWith('>')) {
      return '$bare.unmodifiable';
    }
    return null;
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
    final typeParams = [
      for (final parameter in node.typeParameters) _bareTypeName(parameter),
    ];
    // The parameter NAME is anchored at the hierarchy root while its TYPE keeps
    // this node's own spelling: an overriding `toWire` must keep the inherited
    // named parameters (see [_encoderAnchoredNames]).
    final anchored = _encoderAnchoredNames(node);
    final encoderNames = {
      for (var i = 0; i < typeParams.length; i++)
        typeParams[i]: _encoderName(anchored[i]),
    };
    return Method((m) {
      m
        ..name = 'toWire'
        ..returns = refer('Map<String, Object?>')
        // An intent can be an ENTITY's field (#232), so the entity encodes it
        // through this member and both signatures must carry the same recursion
        // bound (issue #384). The guard mirrors the entity codec's.
        ..optionalParameters.addAll([
          // One encoder per type parameter, mirroring `fromWire<T>`'s decoder
          // (criterion 3 of #1115): a `T` payload field routes through the
          // caller's parameterized encoder instead of only the runtime guard.
          for (final parameter in typeParams)
            Parameter((p) {
              p
                ..name = encoderNames[parameter]!
                ..named = true
                ..type = TypeReference(
                  (t) => t
                    ..symbol =
                        'Map<String, Object?> Function($parameter value, {int depth, int maxDepth})?',
                );
            }),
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
            '${_payloadEntries(payload, typeParams, encoderNames)}};',
          ),
        ]);
    });
  }

  /// The `toWire` encoder parameter name for type parameter [parameter].
  String _encoderName(String parameter) => 'encode$parameter';

  /// The type-parameter names a node's `toWire` ENCODER parameters are named
  /// after, one per entry of `node.typeParameters`.
  ///
  /// Dart requires an overriding method's NAMED optional parameters to keep
  /// the overridden method's names, and an intent class `implements` its
  /// ancestors. A node may RENAME an inherited type parameter (`Leaf<U>
  /// implements Root<U>`), so naming the encoder after the node's LOCAL
  /// spelling (`encodeU`) makes the override invalid:
  ///
  ///     'Leaf.toWire' (... Function(U ...)? encodeU ...) isn't a valid
  ///     override of 'Root.toWire' (... Function(U ...)? encodeT ...)
  ///
  /// The name is therefore anchored at the hierarchy ROOT's declaration,
  /// which is what `superTypes.last` carries (the payload walk reads the same
  /// order), while the parameter's TYPE keeps the node's own spelling. A
  /// parameter the root does not declare (a node adding its own) keeps its
  /// local name: an overriding method MAY add optional named parameters.
  List<String> _encoderAnchoredNames(ZorphyNodeIr node) {
    final own = [
      for (final parameter in node.typeParameters) _bareTypeName(parameter),
    ];
    final root = node.superTypes.isEmpty ? node : node.superTypes.last;
    final anchored = [
      for (final parameter in root.typeParameters) _bareTypeName(parameter),
    ];
    return [
      for (var i = 0; i < own.length; i++)
        i < anchored.length ? anchored[i] : own[i],
    ];
  }

  // ── Value surface (issue #1137) ───────────────────────────────────

  /// `<Name>CopyWith<T> get copyWith => _<Name>CopyWith<T>(this);`
  ///
  /// The same getter-returning-a-callable shape #432 gave every other
  /// archetype: the public interface types each parameter strictly, the
  /// private carrier widens them to `Object? = _sentinel` so an explicit
  /// `null` CLEARS a nullable field while an omitted argument keeps it.
  Method _copyWithGetter(ZorphyNodeIr node) {
    final typeArgs = _typeArgumentList(node);
    return Method((m) {
      m
        ..type = MethodType.getter
        ..name = 'copyWith'
        ..returns = refer('${node.cleanName}CopyWith$typeArgs')
        ..lambda = true
        ..body = Code('_${node.cleanName}CopyWith$typeArgs(this)');
    });
  }

  /// `==` for a concrete intent: identity short-circuit, a runtime-type
  /// guard, then every payload field (inherited ones included).
  Method _equals(ZorphyNodeIr node, List<ZorphyFieldIr> fields) {
    return Method((m) {
      m
        ..name = 'operator =='
        ..returns = refer('bool')
        ..annotations.add(refer('override'))
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = 'other'
              ..type = refer('Object');
          }),
        );
      final checks = [
        for (final field in fields)
          _comparesByContent(node, field)
              ? 'ZorphyCollections.equals(this.${field.name}, '
                    'other.${field.name})'
              : 'this.${field.name} == other.${field.name}',
      ];
      m.body = Code(
        checks.isEmpty
            ? 'if (_zorphyIntentIdentical(this, other)) return true;\n'
                  'return other is ${node.cleanName};'
            : 'if (_zorphyIntentIdentical(this, other)) return true;\n'
                  'return other is ${node.cleanName} && ${checks.join(' && ')};',
      );
    });
  }

  /// `hashCode` over the same payload `==` compares, so equal intents hash
  /// equal. A fieldless generic leaf hashes its class name (its `==` ignores
  /// the type argument), exactly as the archetype emitter's rule (#474).
  Method _hashCode(ZorphyNodeIr node, List<ZorphyFieldIr> fields) {
    return Method((m) {
      m
        ..type = MethodType.getter
        ..name = 'hashCode'
        ..returns = refer('int')
        ..annotations.add(refer('override'))
        ..lambda = true;
      m.body = Code(
        fields.isEmpty
            ? (node.typeParameters.isEmpty
                  ? 'runtimeType.hashCode'
                  : "'${node.cleanName}'.hashCode")
            : 'Object.hashAll(['
                  '${[for (final field in fields) _comparesByContent(node, field) ? 'ZorphyCollections.hash(${field.name})' : field.name].join(', ')}'
                  '])',
      );
    });
  }

  /// The `libraryUri` part of a node's `qualifiedName`.
  String _libraryPrefixOf(ZorphyNodeIr node) {
    final separator = node.qualifiedName.indexOf('#');
    return separator == -1
        ? node.qualifiedName
        : node.qualifiedName.substring(0, separator);
  }

  /// `String intentDigest() => ZorphyIntentDigest.compute(intentName, {...});`
  ///
  /// The field map matches [toWireMethod] minus the wire name for every field
  /// whose wire form is encoder-INDEPENDENT: the digest is taken over the
  /// intent's MEANING (`ZorphyIntentDigest` folds `intentName` in itself), so
  /// the discriminator key cannot change a digest by being renamed.
  ///
  /// `intentDigest()` takes no arguments, so it cannot receive `toWire`'s
  /// per-type-parameter `encode<T>` callbacks. A type-parameter field is
  /// therefore hashed by its encoder-independent wire form (the runtime
  /// capability fallback), while `toWire()` may encode the same field
  /// differently when the caller supplies an encoder. That is the documented
  /// contract: a supplied encoder changes the WIRE payload, never the digest.
  Method _intentDigestMethod(ZorphyNodeIr node, List<ZorphyFieldIr> payload) {
    return Method((m) {
      m
        ..name = 'intentDigest'
        ..returns = refer('String')
        ..body = refer('ZorphyIntentDigest').property('compute').call([
          refer('intentName'),
          // The digest matches `toWire()` field-for-field for every
          // encoder-independent field (its contract above). Reading the raw
          // Enum instance throws in `ZorphyIntentDigest._canonicalJson`, so
          // enum fields go through the SAME encode seam as toWire — names on
          // both sides (issue #313).
          // The key is routed through `dartStringLiteral` (not `literalMap`,
          // which splices a `$`-bearing name raw) so the digest map matches
          // the toWire payload's escaping (zorphy#534).
          CodeExpression(Code(_digestEntries(payload))),
        ]).code;
    });
  }
}
