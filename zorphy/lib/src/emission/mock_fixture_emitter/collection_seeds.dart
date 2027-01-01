/// List and patch sample methods and the seed value entry points.
///
/// Part of `mock_fixture_emitter.dart`; see the facade for the emitter.
part of '../mock_fixture_emitter.dart';

/// The field names a UNIQUE index covers on [node] or an ancestor.
///
/// A unique tuple must stay distinct across seeds, so these components seed
/// linearly in the seed instead of cycling (`seed % 97` repeats every 97).
/// Only `int`/`num`/`double` components are seeded linearly: a `bool`/enum
/// component keeps its natural cycle (it cannot be made unique), and a
/// String already interpolates the seed.
Set<String> _uniqueIndexFields(ZorphyNodeIr node) {
  final fields = <String>{};
  for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
    for (final index in owner.indexes) {
      if (index.unique) fields.addAll(index.fields);
    }
  }
  return fields;
}

extension _MockCollectionSeeds on MockFixtureEmitter {
  /// `static List<Foo> list({int count = 10}) => List<Foo>.generate(…)`
  ///
  /// Every element is `single(seed: index)`, so a list is the same sequence of
  /// values on every run and every principal key in it is unique.
  Method _list(ZorphyNodeIr node) {
    return Method((m) {
      m
        ..name = 'list'
        ..static = true
        ..returns = referType('List<${node.cleanName}>')
        ..optionalParameters.add(
          Parameter((p) {
            p
              ..name = 'count'
              ..named = true
              ..type = referType('int')
              ..defaultTo = const Code('10');
          }),
        )
        ..body = Code(
          'return List<${node.cleanName}>.generate'
          '(count, (index) => single(seed: index));',
        );
    });
  }

  /// `static FooPatch samplePatch()` — one seeded change per field.
  ///
  /// The patch is built through the field's own fluent builder (ISSUE-007), so
  /// the sample is a real, applicable patch rather than a hand-assembled map. A
  /// field whose patch side carries something other than a raw value — a nested
  /// Zorphy reference carries a sub-patch — is skipped rather than emitted as a
  /// call that would not type-check.
  ///
  /// A dispatch node returns a LEAF's patch rather than its own: a sealed root
  /// patch is implicitly abstract, so the root's class cannot be instantiated
  /// directly. Its concrete subtype patches extend it, so the result is still
  /// typed `<Root>Patch` and applies to any leaf of the hierarchy.
  Method _samplePatch({
    required ZorphyNodeIr node,
    required List<ZorphyFieldIr> payload,
    required List<ZorphyNodeIr> leaves,
    required bool isDispatch,
    required bool isForeignBase,
    required Map<String, ZorphyMock> mockSeeds,
  }) {
    final patchName = '${node.cleanName}Patch';
    return Method((m) {
      m
        ..name = 'samplePatch'
        ..static = true
        ..returns = referType(patchName);

      if (isForeignBase) {
        // #1399: an abstract base with no local concrete subtype has no
        // patch this part can build; throw rather than name a missing patch.
        m.body = _unsupported(
          node,
          'no concrete subtype is emittable in this library '
          '(a cross-library base with all-foreign subtypes)',
        );
        return;
      }

      if (isDispatch) {
        if (leaves.isEmpty) {
          // A dispatch node with no emittable concrete leaf in this library has
          // no samplePatch to build — mirror the isForeignBase guard instead
          // of crashing on `leaves.first` (generic dispatch child under a
          // non-generic root, #1399 cross-library bases).
          m.body = _unsupported(
            node,
            'a dispatch node has no concrete leaf that is emittable in this '
            'library',
          );
          return;
        }
        m.body = Code(
          'return ${MockFixtureEmitter.mockDataName(leaves.first)}.samplePatch();',
        );
        return;
      }

      final statements = <Code>[Code('var patch = $patchName();')];
      for (final field in payload) {
        if (!MockFixtureEmitter.hasFluentBuilder(field)) continue;
        final value = _seedValue(
          field: field,
          seedExpression: literalNum(0),
          hint: mockSeeds[field.name],
          // `samplePatch()` has no `depth` parameter of its own.
          depthExpression: '1',
        );
        // A field whose type has no seed is skipped on the patch side too: its
        // builder takes a value, and there is none to give it.
        if (value == null) continue;
        statements.add(
          Code(
            'patch = patch.with${_capitalize(MockFixtureEmitter.memberName(field.name))}'
            '(${_render(value)});',
          ),
        );
      }
      statements.add(refer('patch').returned.statement);
      m.body = Block.of(statements);
    });
  }

  /// The seed [Expression] for one field, or `null` when the field's type is
  /// outside the surface this emitter can seed.
  ///
  /// Precedence: a `@ZorphyMock(example: …)` literal, then a reserved
  /// `@ZorphyMock(preset: …)`, then the type-derived default. [seedExpression]
  /// is spliced into the default so the value varies with the caller's seed,
  /// while a hint stays constant — a preset names a SHAPE, not a sequence.
  ///
  /// A hint is only used when it fits the field's declared type
  /// ([_presetFitsType] / [_exampleFitsType]): a `price` on an `int` field, an
  /// `email` on a `bool`, or an example of the wrong shape falls through to the
  /// type default rather than emitting a literal the parameter would reject.
  ///
  /// [unique] components IGNORE hints: a constant hint would repeat the tuple
  /// across seeds, defeating the uniqueness the index exists to enforce.
  Expression? _seedValue({
    required ZorphyFieldIr field,
    required Expression seedExpression,
    ZorphyMock? hint,
    bool unique = false,
    String depthExpression = 'depth + 1',
  }) {
    // The hint is consulted FIRST and independently of the type-derived seed
    // (zorphy#1073): a type this emitter cannot seed on its own (a concrete
    // union root, a `Uri`, a type variable) is exactly the case a
    // `@ZorphyMock` hint exists for, so a `null` default must not veto it.
    final effectiveHint = hint ?? field.mockHint;
    if (effectiveHint != null && !unique) {
      final example = effectiveHint.example;
      if (example != null && _exampleFitsType(example, field.type)) {
        return _exampleLiteral(example);
      }
      final preset = effectiveHint.preset;
      if (preset != null &&
          ZorphyMockPresets.all.contains(preset) &&
          _presetFitsType(preset, field.type)) {
        return _presetLiteral(preset, field);
      }
      // An unrecognized preset is a consumer-defined seed, and a recognized
      // one that does not fit the field is unusable: both fall through to the
      // type-derived default.
    }

    return _defaultSeedValue(
      field,
      seedExpression,
      unique: unique,
      depthExpression: depthExpression,
    );
  }
}
