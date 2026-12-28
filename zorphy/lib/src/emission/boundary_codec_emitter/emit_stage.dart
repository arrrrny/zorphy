/// Emit stage: the public fromWire/toWire and JSON alias entry points.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

extension BoundaryEmitStage on BoundaryCodecEmitter {
  /// The wire-decoding member for [node].
  ///
  /// [additionalNodes] names further classes in the same library that a field
  /// may reference as a nested hierarchy node — a leaf cannot reach its
  /// siblings through `directSubTypes`, so a `List<Sibling>` field only
  /// resolves once the sibling's name is known here.
  Method fromWire(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
    // #1399: the full same-package graph, so a non-leaf base whose subtypes
    // are all foreign stubs instead of emitting a `fromTrusted` on an abstract
    // base (which has no such constructor).
    PolymorphicIr? fullIr,
  }) {
    // Every generic node emits a codec-parameterized `fromWire` (ZRP-009,
    // #272; generalized to dispatch nodes by #1060): a static member cannot
    // see the class type parameters, so they are RE-DECLARED on the method and
    // one decoder is taken per parameter. A dispatch node forwards those
    // decoders positionally to the generic leaf it routes to.
    final generic = node.typeParameters.isNotEmpty;
    final typeParams = generic ? _bareNames(node.typeParameters) : <String>[];
    return Method((m) {
      m
        ..name = 'fromWire'
        ..static = true
        ..returns = referType(
          'ZorphyBoundaryResult<${_resultType(node, typeParams)}>',
        );
      // A static member cannot reference the class type parameters, so a
      // generic `fromWire` RE-DECLARES them on the method itself — WITH their
      // bounds (`T extends num`), or the re-declared `T` would not satisfy the
      // class's own bound and the return type would not type-check.
      for (final parameter in node.typeParameters) {
        if (generic) m.types.add(_genericParameterSpec(parameter));
      }
      m.requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'raw'
            ..type = referType('Map<String, Object?>');
        }),
      );
      // Schema-evolution policy and recursion guard (issue #384). Both are
      // OPTIONAL with the pre-#384 defaults (`tolerant`, `maxDepth: 64`), so
      // every existing call site and the `fromJson` alias keep type-checking.
      // The bound is the codec's own `maxDepth` when it was configured with
      // one (the generators that build a bounded hierarchy set it once), so
      // decode and encode agree on the SAME number instead of a second
      // hardcoded 64 that a caller could not observe or change.
      m.optionalParameters.addAll([
        Parameter((p) {
          p
            ..name = 'mode'
            ..named = true
            ..type = referType('ZorphyWireMode')
            ..defaultTo = const Code('ZorphyWireMode.tolerant');
        }),
        Parameter((p) {
          p
            ..name = 'depth'
            ..named = true
            ..type = referType('int')
            ..defaultTo = const Code('0');
        }),
        Parameter((p) {
          p
            ..name = 'maxDepth'
            ..named = true
            ..type = referType('int')
            ..defaultTo = Code('${maxDepth ?? 64}');
        }),
      ]);
      // One decoder per type parameter, in declaration order. Each consumes
      // the field's raw map (so `Product.fromWire` can be passed directly)
      // and its violations merge with the wrapper field violations.
      //
      // The recursion policy is part of the decoder's CONTRACT, not something
      // the wrapper re-applies: a parameter's decoder is an arbitrary function
      // the caller supplies, so it receives `mode`, `depth` and `maxDepth` and
      // is responsible for forwarding them into the type argument's own
      // `fromWire`. A decoder typed `raw`-only would re-enter at `depth: 0`
      // and in tolerant mode, silently discarding the guard for every generic
      // recursion (a 20 000-level `Box` still overflowed with `maxDepth: 2`).
      for (final parameter in typeParams) {
        m.requiredParameters.add(
          Parameter((p) {
            p
              ..name = _decoderName(parameter)
              // A function type is stored verbatim in the symbol (the same
              // escape-free trick `referType` uses for nullable types):
              // code_builder's `FunctionType` carries no parameter names.
              ..type = TypeReference(
                (t) => t
                  ..symbol =
                      'ZorphyBoundaryResult<$parameter> Function(Map<String, Object?> raw, {ZorphyWireMode mode, int depth, int maxDepth})',
              );
          }),
        );
      }
      final upcaster = node.migrateWire ?? migrateWire;
      if (upcaster != null && node.migrateWireName == null) {
        m.optionalParameters.add(
          Parameter((p) {
            p
              ..name = 'migrateWire'
              ..named = true
              ..type = TypeReference(
                (t) => t..symbol = 'Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?',
              )
              ..defaultTo = const Code('null');
          }),
        );
      }
      final mode = constructMode(node, fullIr, localQualNames: localQualNames);
      m.body = Block.of(
        mode == ConstructMode.self
            ? _leafFromWireBody(
                node,
                fields,
                _known(node, additionalNodes),
                typeParams,
              )
            : mode == ConstructMode.dispatchLocal
            ? _dispatchFromWireBody(node, typeParams)
            : _foreignBaseStub(node),
      );
    });
  }

  /// The wire-encoding member for [node].
  ///
  /// A dispatch node delegates to the matching leaf; a leaf writes its own
  /// fields and its discriminator. A generic node takes one encoder per type
  /// parameter, in declaration order; a field that mentions a parameter routes
  /// through that parameter's encoder.
  ///
  /// [maxDepth] bounds the encoding recursion the same way the decode side is
  /// bounded (issue #384): a self-referencing value graph would otherwise
  /// recurse until the isolate overflows. The default is `null` — unbounded,
  /// the pre-#384 behaviour — so every existing call site keeps compiling and
  /// a caller that decodes untrusted input can pass the SAME bound to both
  /// directions.
  Method toWire(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
    int? maxDepth,
    List<String>? encoderParameters,
  }) {
    // Mirror `fromWire`: every generic node gets the codec-parameterized
    // surface (ZRP-009, #272; generalized to dispatch nodes by #1060).
    final generic = node.typeParameters.isNotEmpty;
    final typeParams = generic ? _bareNames(node.typeParameters) : <String>[];
    // `encoderParameters: const []` emits the same body WITHOUT the
    // per-type-parameter encoder parameters. It exists for a generic node
    // whose hierarchy has no codec at all (its root is a generic dispatch
    // node): the class still declares `ZorphyBoundedWireEncodable`, so it must
    // declare `toWire()`, and with no encoder to forward a `T` value falls
    // back to the runtime capability guard. `null` (the default)
    // declares one encoder per type parameter.
    final encoders = encoderParameters ?? typeParams;
    // The emitted PARAMETER names, anchored at the hierarchy root so an
    // override keeps them (see [_encoderAnchoredNames]); the TYPE of each one
    // still carries this node's own spelling.
    final anchored = _encoderAnchoredNames(node);
    final encoderNames = <String>[
      for (var i = 0; i < encoders.length; i++)
        i < anchored.length ? anchored[i] : encoders[i],
    ];
    // Local type-parameter name -> the encoder PARAMETER name it is emitted as,
    // so the body reads the parameter that actually exists.
    final encoderNameFor = <String, String>{
      for (var i = 0; i < encoders.length; i++)
        encoders[i]: _encoderName(encoderNames[i]),
    };
    return Method((m) {
      m
        ..name = 'toWire'
        ..returns = referType('Map<String, Object?>');
      // The depth guard's knobs, named and optional. `depth` lets a nested
      // encode continue the parent's count instead of restarting at zero.
      m.optionalParameters.addAll([
        Parameter((p) {
          p
            ..name = 'depth'
            ..named = true
            ..type = referType('int')
            ..defaultTo = const Code('0');
        }),
        if (maxDepth != null)
          Parameter((p) {
            p
              ..name = 'maxDepth'
              ..named = true
              ..type = referType('int')
              ..defaultTo = Code('$maxDepth');
          }),
      ]);
      // One encoder per type parameter, in declaration order.
      //
      // NAMED and OPTIONAL, not required positional: the generated class
      // implements `ZorphyBoundedWireEncodable`, whose `toWire()` declares the
      // recursion knobs as optional named parameters, so every added
      // parameter must be optional or the override is invalid (`GMBox.toWire
      // has more required arguments than those of overridden method`). A
      // caller that needs an exact codec for `T` still
      // passes it; the no-argument interface call falls back to the runtime
      // guard in `_encodeTypeParameter`.
      for (var i = 0; i < encoders.length; i++) {
        m.optionalParameters.add(
          Parameter((p) {
            p
              ..name = _encoderName(encoderNames[i])
              ..named = true
              // Stored verbatim in the symbol for the same reason as the
              // decoder: a function type carries its parameter name `value`.
              // The recursion knobs are part of the contract, exactly as on
              // the decode side, so a recursive generic encode cannot reset
              // the bound.
              ..type = TypeReference(
                (t) => t
                  ..symbol =
                      'Map<String, Object?> Function(${encoders[i]} value, {int depth, int maxDepth})?',
              );
          }),
        );
      }
      // A sealed union root's dispatch body is unreachable dead code (#560):
      // the union is `sealed` and every concrete leaf overrides `toWire`, so
      // dynamic dispatch always selects a leaf implementation. A concrete body
      // here leaves an unkillable `maxDepth = 64` mutant at the root (the
      // default can never be read). Emit an abstract declaration (no body)
      // instead; the leaves keep their concrete, fully-mutable bodies.
      final abstractRoot =
          node.isUnion && node.isSealedRoot && !node.isConcreteLeaf;
      if (!abstractRoot) {
        m.body = Block.of(
          node.isConcreteLeaf
              ? _leafToWireBody(
                  node,
                  fields,
                  _known(node, additionalNodes),
                  typeParams,
                  encoders: encoders,
                  encoderNames: encoderNameFor,
                )
              : _dispatchToWireBody(node, encoders),
        );
      }
    });
  }

  /// Both members for [node], in injection order (`fromWire`, `toWire`).
  List<Method> emitCodec(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
    PolymorphicIr? fullIr,
  }) => [
    fromWire(node, fields, additionalNodes: additionalNodes, fullIr: fullIr),
    toWire(node, fields, additionalNodes: additionalNodes, maxDepth: maxDepth),
    ..._defaultMethods(node, fields[node.className] ?? const <BoundaryField>[]),
  ];

  /// A documented throw for a non-leaf base with no local concrete subtype
  /// (#1399): this part cannot deserialize an abstract base, and a
  /// `fromTrusted` call would not compile on it. The signature (knobs,
  /// generic decoders) is the normal [fromWire]'s; only the body throws.
  List<Code> _foreignBaseStub(ZorphyNodeIr node) {
    final message =
        '${node.cleanName} is an abstract base with no concrete subtype in '
                'this library; deserialize a concrete subtype instead.'
            .replaceAll(r'$', r'\$');
    return [Code("throw UnsupportedError('$message');")];
  }

  /// The `dart:convert` / ecosystem-compat `toJson` alias over [toWire] (#310).
  ///
  /// Emitted ONLY where a zero-arg `toJson() => toWire()` typechecks: a
  /// non-generic node, whose [toWire] takes no codec parameter. A generic node's
  /// [toWire] is codec-parameterized (ZRP-009, #272), so a zero-arg `toJson`
  /// would not compile — there the alias is skipped and this returns `null`.
  ///
  /// The alias is pure compat sugar: it projects the boundary codec, it does
  /// not move serialization policy onto the entity.
  Method? toJson(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
  }) {
    if (node.typeParameters.isNotEmpty) return null;
    return Method((m) {
      m
        ..name = 'toJson'
        ..returns = referType('Map<String, dynamic>')
        ..body = const Code('return toWire();');
    });
  }

  /// The `dart:convert` / ecosystem-compat `fromJson` alias over [fromWire]
  /// (#310).
  ///
  /// Emitted ONLY where the zero-arg shape typechecks (a non-generic node); a
  /// generic node's [fromWire] re-declares its type parameters and takes a
  /// decoder per parameter, so the alias is skipped and this returns `null`.
  ///
  /// It aliases the STRICT validating [fromWire], never `fromTrusted`: the
  /// trust boundary is unchanged, this is only the ecosystem-compat name.
  Method? fromJson(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
  }) {
    if (node.typeParameters.isNotEmpty) return null;
    return Method((m) {
      m
        ..name = 'fromJson'
        ..static = true
        ..returns = referType(
          'ZorphyBoundaryResult<${_resultType(node, const [])}>',
        )
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = 'json'
              ..type = referType('Map<String, dynamic>');
          }),
        )
        ..body = Code('return ${node.cleanName}.fromWire(json);');
    });
  }

  /// The codec members for [node] WITH the #310 compat aliases appended when
  /// they typecheck: `fromWire`, `toWire`, then `fromJson`, `toJson` for a
  /// non-generic node, or just `fromWire`, `toWire` for a generic one.
  List<Method> emitJsonAliases(
    ZorphyNodeIr node,
    Map<String, List<BoundaryField>> fields, {
    Set<String> additionalNodes = const {},
    PolymorphicIr? fullIr,
  }) => [
    ...emitCodec(
      node,
      fields,
      additionalNodes: additionalNodes,
      fullIr: fullIr,
    ),
    ?fromJson(node, fields, additionalNodes: additionalNodes),
    ?toJson(node, fields, additionalNodes: additionalNodes),
  ];
}
