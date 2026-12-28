/// The generated mock class and its single-value methods.
///
/// Part of `mock_fixture_emitter.dart`; see the facade for the emitter.
part of '../mock_fixture_emitter.dart';

/// The body of a builder that refuses to emit a value: a documented
/// [UnsupportedError] naming the node and why.
///
/// A throw beats a call that does not compile, and it keeps the emitted
/// class usable for its other members (`list()` and `samplePatch()` still
/// resolve, and a `samplePatch()` covers whatever it can seed).
Code _unsupported(ZorphyNodeIr node, String reason) {
  final message =
      '${MockFixtureEmitter.mockDataName(node)} has no seedable value: $reason'
          .replaceAll(r'$', r'\$');
  return Code("throw UnsupportedError('$message');");
}

extension _MockClassSpec on MockFixtureEmitter {
  /// The `<Name>MockData` class of [node].
  ///
  /// #1399: [fullIr] is the full same-package graph. A non-leaf base whose
  /// subtypes are all foreign (other libraries) gets a throwing stub — it is
  /// abstract and this part has no leaf to build, so a `fromTrusted` call
  /// would not compile. Dispatch arms stay LOCAL leaves (this part may only
  /// reference them); a full-graph leaf constructs itself as before.
  Class _classSpec(
    ZorphyNodeIr node,
    Map<String, ZorphyMock> mockSeeds,
    PolymorphicIr? fullIr,
  ) {
    // Only leaves this emitter actually emits can be rotation arms: a generic
    // leaf is skipped, so naming its MockData would reference an undefined
    // class. Arms are LOCAL descendant leaves (issue #1383 — this part may only
    // reference its own library's leaves), never the node itself (#1399: a
    // cross-library base has no local children and must stub, not recurse).
    final local = _localQualNames;
    // Arms are the LOCAL leaves INCLUDING the node itself when it is a leaf
    // (issue #1383 locality — this part may only reference its own library's
    // leaves), matching the pre-#1399 `_localLeaves` semantics so a leaf keeps
    // its `list`/`samplePatch`. The dispatch/MODE uses descendantLeaves
    // (never the node itself) via constructMode, so a cross-library base still
    // stubs instead of dispatching to itself (#1399).
    final arms = [
      for (final leaf in MockFixtureEmitter.leavesOf(node))
        if ((local == null || local.contains(leaf.qualifiedName)) &&
            leaf.typeParameters.isEmpty)
          leaf,
    ];
    final mode = constructMode(node, fullIr, localQualNames: _localQualNames);
    // An empty arm list is the foreign-base stub: a non-generic parent whose
    // only local descendant is generic has no dispatch arms, and leaving
    // isDispatch true would emit `switch (seed % 0)` (IntegerDivisionByZero).
    // The shared constructMode is untouched (the boundary codec relies on its
    // generic-leaf dispatch); this guard is mock-path only.
    final isDispatch = mode == ConstructMode.dispatchLocal && arms.isNotEmpty;
    final isForeignBase =
        mode == ConstructMode.foreignBase ||
        (mode == ConstructMode.dispatchLocal && arms.isEmpty);
    final payload = MockFixtureEmitter.payloadFields(node);

    return Class((c) {
      c.name = MockFixtureEmitter.mockDataName(node);
      // A namespace of static builders: a private constructor keeps it
      // uninstantiable without an analyzer-visible `abstract` on a class that
      // only ever holds statics.
      c.constructors.add(Constructor((k) => k.name = '_'));

      c.methods.add(
        _single(
          node: node,
          payload: payload,
          leaves: arms,
          isDispatch: isDispatch,
          isForeignBase: isForeignBase,
          mockSeeds: mockSeeds,
        ),
      );
      c.methods.add(_maybeSingle(node));
      // #1400 review: a non-leaf with no local concrete leaf gets the
      // throwing namespace only (_single/_maybeSingle throw for the
      // empty-local-leaf case); list/samplePatch are omitted because they
      // would reference a patch this part does not emit.
      if (arms.isNotEmpty) c.methods.add(_list(node));
      if (arms.isNotEmpty && node.archetype == ArchetypeKind.entity) {
        c.methods.add(
          _samplePatch(
            node: node,
            payload: payload,
            leaves: arms,
            isDispatch: isDispatch,
            isForeignBase: isForeignBase,
            mockSeeds: mockSeeds,
          ),
        );
      }
    });
  }

  /// `static Foo single({int seed = 0, int depth = 0}) => …`
  ///
  /// A dispatch node rotates across its concrete leaves; anything else
  /// constructs itself through its own `fromTrusted`, seeded field by field.
  ///
  /// A field this emitter cannot seed is left out of the argument map when it
  /// is NULLABLE (`fromTrusted`'s nullable parameters are optional, so the
  /// value stays `null`), and makes the whole builder throw a documented
  /// [UnsupportedError] when it is not — a required parameter has no value
  /// this emitter could honestly supply, and a fabricated `String` would not
  /// compile at the call site.
  ///
  /// `depth` is internal nesting bookkeeping, not a consumer knob: a caller
  /// starts at 0 and every nested seed passes `depth + 1`, so
  /// [_depthGuard]'s cap is what terminates a cyclic contract graph.
  Method _single({
    required ZorphyNodeIr node,
    required List<ZorphyFieldIr> payload,
    required List<ZorphyNodeIr> leaves,
    required bool isDispatch,
    required bool isForeignBase,
    required Map<String, ZorphyMock> mockSeeds,
  }) {
    final keyType = _compositeKeyType(node);
    return Method((m) {
      m
        ..name = 'single'
        ..static = true
        ..returns = referType(node.cleanName)
        ..optionalParameters.addAll([
          _seedParameter(),
          _depthParameter(),
          if (keyType != null) _keyParameter(keyType),
        ]);

      final guard = _seedsNested(this, node) ? _depthGuard(node) : null;
      void body(Code inner) => m.body = Block.of([?guard, inner]);

      if (isDispatch) {
        final arms = [
          for (var index = 0; index < leaves.length; index++)
            '$index => ${MockFixtureEmitter.mockDataName(leaves[index])}'
                '.single(seed: seed, depth: depth'
                '${keyType == null ? '' : ', key: key'}),',
        ];
        body(
          Code(
            'return switch (seed % ${leaves.length}) { ${arms.join(' ')} '
            "_ => throw StateError('seed outside the rotation'), };",
          ),
        );
        return;
      }

      if (isForeignBase) {
        // #1399: an abstract base with no concrete subtype in this library
        // cannot construct itself; a documented throw beats a `fromTrusted`
        // call that would not compile on an abstract type.
        body(
          _unsupported(
            node,
            'no concrete subtype is emittable in this library '
            '(a cross-library base with all-foreign subtypes)',
          ),
        );
        return;
      }

      if (payload.isEmpty) {
        // A fieldless LEAF's generated constructor takes no arguments. An
        // intent's constructor is not const (IntentEmitter emits no const
        // factory), so only the other archetypes may use the const form.
        body(
          Code(
            node.archetype == ArchetypeKind.intent
                ? 'return ${node.cleanName}();'
                : 'return const ${node.cleanName}();',
          ),
        );
        return;
      }

      final arguments = <String, Expression>{};
      final uniqueFields = _uniqueIndexFields(node);
      ZorphyFieldIr? blockedBy;
      for (final field in payload) {
        final value = _seedValue(
          field: field,
          seedExpression: refer('seed'),
          hint: mockSeeds[field.name],
          unique: uniqueFields.contains(field.name),
        );
        if (value != null) {
          // A composite identity component is pinned from the caller's key
          // when one was supplied, and seeded as usual otherwise (zorphy#997):
          // `key != null ? key.sku : <seed>` promotes `key` in the true arm.
          arguments[field.name] =
              keyType != null && node.principalKeyFields.contains(field.name)
              ? CodeExpression(
                  Code('key != null ? key.${field.name} : ${_render(value)}'),
                )
              : value;
          continue;
        }
        if (!field.isNullable) blockedBy ??= field;
      }

      final blocked = blockedBy;
      if (blocked != null) {
        body(
          _unsupported(
            node,
            '${blocked.name} is ${blocked.type}, '
            'which this emitter cannot seed',
          ),
        );
        return;
      }

      // An intent constructs through its plain named-parameter constructor
      // (#232): it carries no `fromTrusted` for the mock to call.
      final construct = node.archetype == ArchetypeKind.intent
          ? referType(node.cleanName).newInstance(const [], arguments)
          : referType(node.cleanName)
                .newInstanceNamed('fromTrusted', const [], arguments);
      body(construct.returned.statement);
    });
  }

  /// `static Foo? maybeSingle({int seed = 0, int depth = 0})` — the seed a
  /// caller that can carry a `null` takes, instead of [single]'s refusal.
  ///
  /// A nullable nested field and every collection element seed through this,
  /// because the pre-#821 emitter answered both with an OMISSION (a `null`
  /// field, an empty collection). Delegating to `single()` and swallowing the
  /// documented [UnsupportedError] keeps that: a nested node with no seed of
  /// its own, and a nesting that hit [_depthGuard]'s cap, both come back as
  /// `null` here rather than as a throw the caller cannot escape.
  Method _maybeSingle(ZorphyNodeIr node) {
    return Method((m) {
      m
        ..name = 'maybeSingle'
        ..static = true
        ..returns = referType('${node.cleanName}?')
        ..optionalParameters.addAll([_seedParameter(), _depthParameter()])
        ..body = const Code(
          'try { return single(seed: seed, depth: depth); } '
          'on UnsupportedError { return null; }',
        );
    });
  }
}
