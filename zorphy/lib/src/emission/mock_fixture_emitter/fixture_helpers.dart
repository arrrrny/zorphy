/// Wire-fixture helper specs and the remaining private helpers.
///
/// Part of `mock_fixture_emitter.dart`; see the facade for the emitter.
part of '../mock_fixture_emitter.dart';

/// Whether [type] names a Zorphy reference anywhere inside it — the type
/// itself (`$Box`), or an element/value argument of a collection
/// (`List<$Box>`, `Map<String, $Box>`, `List<Map<String, $Box>>`).
///
/// Every `$` in a field type is a Zorphy reference: `$` is not legal in an
/// ordinary Dart identifier, so no false positive is possible and no
/// wrapper-stripping grammar is needed.
bool _namesZorphyType(String type) => type.contains(r'$');

String _capitalize(String value) =>
    value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

bool _supportsWireFixtures(ZorphyNodeIr node) =>
    node.archetype == ArchetypeKind.entity ||
    node.archetype == ArchetypeKind.intent ||
    // #1451: state/value (and a @ZorphyUnion, which lowers to `value`) must
    // also emit `<Name>WireFixtures` — the boundary-capability matrix covers
    // every archetype, so the mock fixture emitter must too.
    node.archetype == ArchetypeKind.state ||
    node.archetype == ArchetypeKind.value;

Code _corruptMapsBody(MockFixtureEmitter emitter, ZorphyNodeIr node) {
  final leaves = [
    for (final leaf in emitter._localLeaves(node))
      if (leaf.typeParameters.isEmpty) leaf,
  ];
  final isDispatch = leaves.isNotEmpty && !node.isConcreteLeaf;

  // A dispatch node's `fromWire` validates the discriminator, and a
  // hierarchy intent leaf validates its own tag (#1095) in
  // `_leafFromWireBody`. The discriminator corruptions below are emitted
  // only for a dispatch node: `validMap()` carries a leaf's correct tag, so
  // a corrupted payload field already makes every leaf map a `BoundaryErr`,
  // and a tag corruption would only duplicate the same `/kind` path.
  final isPolymorphicRoot = !node.isConcreteLeaf;

  final rootCorruptions = <Code>[];
  if (isPolymorphicRoot && node.discriminatorKey.isNotEmpty) {
    // The discriminator key is a WIRE key: emit it through dartStringLiteral
    // so a key with quotes/backslashes stays one valid Dart string literal
    // (issue #1451 — a raw '$key' would break the generated literal).
    final keyLit = dartStringLiteral(node.discriminatorKey);
    rootCorruptions.add(
      Code(
        'maps.add(Map<String, Object?>.of(base)..remove($keyLit));'
        ' // missing discriminator',
      ),
    );
    rootCorruptions.add(
      Code(
        'maps.add(Map<String, Object?>.of(base)..[ $keyLit ] ='
        " '__unknown_discriminator__'); // unknown discriminator",
      ),
    );
  }

  // Every emittable leaf is a rotation arm of `single(seed:)`, so a base
  // per leaf index covers EVERY concrete payload in the hierarchy from the
  // root fixtures class — not just `leaves.first`. A consumer driving a
  // boundary gate from the root class alone then gets one corrupted payload
  // per required field across all leaves.
  //
  // The corruptions are collected per target FIRST, so a base local is
  // declared only when something references it (#1128): a zero-field node
  // corrupts nothing, and `unused_local_variable` is a warning that still
  // fails a consumer's `analyze` gate.
  final targets = isDispatch ? leaves : <ZorphyNodeIr>[node];
  final targetCorruptions = <int, List<Code>>{};
  for (var targetIndex = 0; targetIndex < targets.length; targetIndex++) {
    final baseName = targetIndex == 0 ? 'base' : 'base$targetIndex';
    final corruptions = <Code>[];
    for (final field in MockFixtureEmitter.payloadFields(
      targets[targetIndex],
    )) {
      // An ignored field is omitted from `validMap()` and never read by the
      // tolerant decoder, so corrupting its (absent) key would still decode as
      // `BoundaryOk` instead of the `BoundaryErr` the gate expects.
      if (field.isIgnored) continue;
      // The corruption keys the WIRE map by the field's WIRE name
      // (`@ZorphyField(wireName: …)` / `@JsonKey`), not the Dart field name
      // (issue #1451 — corruptMaps must corrupt the key the wire actually
      // carries, or a renamed field slips through uncorrupted).
      final wireKey = field.wireName ?? field.name;
      if (!field.isNullable && field.constructorDefault == null) {
        corruptions.add(
          Code(
            'maps.add(Map<String, Object?>.of($baseName)'
            '..remove(${dartStringLiteral(wireKey)}));',
          ),
        );
      }
      final corruptVal = _corruptValueForType(field.type);
      // An unrecognized type cannot be corrupted honestly: the codec
      // classifies `Object`/`dynamic` as scalar and would accept a numeric
      // literal. Skipping the wrong-type map keeps the "100% BoundaryErr"
      // gate true; the missing-key map still covers required fields.
      if (corruptVal != null) {
        corruptions.add(
          Code(
            'maps.add(Map<String, Object?>.of($baseName)'
            '..[ ${dartStringLiteral(wireKey)} ] = $corruptVal);',
          ),
        );
      }
    }
    if (corruptions.isNotEmpty) targetCorruptions[targetIndex] = corruptions;
  }

  final statements = <Code>[];
  if (rootCorruptions.isNotEmpty || targetCorruptions.containsKey(0)) {
    statements.add(const Code('final base = validMap();'));
  }
  statements.add(const Code('final maps = <Map<String, Object?>>[];'));
  statements.addAll(rootCorruptions);
  statements.addAll(targetCorruptions[0] ?? const []);
  for (final entry in targetCorruptions.entries) {
    if (entry.key == 0) continue;
    statements.add(
      Code('final base${entry.key} = validMap(seed: ${entry.key});'),
    );
    statements.addAll(entry.value);
  }

  statements.add(refer('maps').returned.statement);
  return Block.of(statements);
}

/// A wrong-typed literal for [declaredType], or `null` when no honest
/// corruption is possible (e.g. `Object` / `dynamic` / unknown types).
String? _corruptValueForType(String declaredType) {
  final type = declaredType.replaceAll('?', '').trim();
  if (type == 'String') {
    return '12345';
  } else if (type == 'int') {
    return "'not-an-int'";
  } else if (type == 'double' || type == 'num') {
    return "'not-a-number'";
  } else if (type == 'bool') {
    return "'not-a-bool'";
  } else if (type == 'DateTime') {
    return "'not-a-datetime'";
  } else if (type.startsWith('List') || type.startsWith('Set')) {
    return "'not-a-list'";
  } else if (type.startsWith('Map')) {
    return "'not-a-map'";
  } else {
    // `Object` / `dynamic` (and any type this emitter cannot classify) is
    // decoded by `_boundaryAs<Object>`, where `12345 is Object` passes — a
    // fabricated numeric "corruption" would decode to BoundaryOk.
    return null;
  }
}

/// A stable per-field offset so two fields of the same type do not collide.
///
/// Derived from the field name only — never from `Object.hashCode`, which is
/// not stable across processes and would make a golden fixture churn.
int _stableOffset(String fieldName) {
  var sum = 0;
  for (var i = 0; i < fieldName.length; i++) {
    sum = (sum * 31 + fieldName.codeUnitAt(i)) % 1000;
  }
  return sum;
}

extension _MockFixtureHelpers on MockFixtureEmitter {
  /// The `<Name>WireFixtures` class of [node].
  Class _wireFixturesClassSpec(ZorphyNodeIr node) {
    return Class((c) {
      c.name = MockFixtureEmitter.wireFixturesName(node);
      c.constructors.add(Constructor((k) => k.name = '_'));

      c.methods.add(
        Method((m) {
          m
            ..name = 'validMap'
            ..static = true
            ..returns = refer('Map<String, Object?>')
            ..optionalParameters.add(_seedParameter())
            ..body = Code(
              'return ${MockFixtureEmitter.mockDataName(node)}.single(seed: seed).toWire();',
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'corruptMaps'
            ..static = true
            ..returns = refer('List<Map<String, Object?>>')
            ..body = _corruptMapsBody(this, node);
        }),
      );
    });
  }
}

/// A deterministic identifier for [slug] at [seed].
///
/// Shaped like a UUID (8-4-4-4-12) so a consumer that parses ids keeps working,
/// but derived purely from its inputs — never from `Random`, whose sequence is
/// not part of this contract.
///
/// Every group is a fixed-width slice of the hash rendered in UNSIGNED space:
/// Dart's `int` is 64-bit SIGNED, so `hash & 0xFFFFFFFFFFFFFFFF` is a no-op
/// (`0xFFFFFFFFFFFFFFFF == -1`) and `toRadixString(16)` then renders a leading
/// `-`. Masking with `0x7FFFFFFFFFFFFFFF` keeps the high bit clear, and
/// `padLeft` per group keeps each slice its declared width — a consumer that
/// validates ids with the canonical regex depends on both.
String uuidSeed(String slug, int seed) {
  var hash = 0xcbf29ce484222325;
  for (final unit in '$slug-$seed'.codeUnits) {
    hash = (hash ^ unit) * 0x100000001b3;
    hash &= 0xFFFFFFFFFFFFFFFF;
  }
  final bits = hash & 0x7FFFFFFFFFFFFFFF;
  final hex = bits.toRadixString(16).padLeft(16, '0');
  final tail = (bits & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-4'
      '${hex.substring(12, 15)}-8'
      '${((bits >> 12) & 0x3FF).toRadixString(16).padLeft(3, '0')}'
      '-$tail${hex.substring(0, 4)}';
}

/// The public emission pipeline, kept out of the library file so it stays
/// under the #1026 module ceiling.
extension MockFixtureEmitterPipeline on MockFixtureEmitter {
  /// Emits one `<Name>MockData` class per node of [root]'s hierarchy — the
  /// root and every concrete leaf below it, in depth-first pre-order — so a
  /// root's rotation arms resolve against classes emitted by the same call.
  ///
  /// A node whose declaration carries type parameters is SKIPPED, along with
  /// everything below it: `Box<T>MockData` and `Box<T>.fromTrusted(...)` are
  /// not legal Dart, and `T` is not a type this seeder can produce a value for.
  /// That is the same fail-closed posture the generator takes for a generic
  /// hierarchy (`PatchGenerator.shouldGenerate`), and it is why a generator
  /// calling this per node never sees a class it cannot compile.
  ///
  /// [mockSeeds] maps a FIELD name to its `@ZorphyMock` hint; the hint applies
  /// wherever that name is seeded in this hierarchy.
  String emit(
    ZorphyNodeIr root, {
    Map<String, ZorphyMock> mockSeeds = const {},
    Set<String> knownContracts = const {},
    Map<String, String> interfaceContracts = const {},
    Set<String>? localQualNames,
    // #1399: the FULL same-package graph so a non-leaf base whose subtypes
    // are all foreign is stubbed rather than emitting a `fromTrusted` an
    // abstract base does not have.
    PolymorphicIr? fullIr,
  }) {
    final specs = <Spec>[];
    _localQualNames = localQualNames;
    // Collect the CONCRETE names first: a field may reference a leaf that a
    // depth-first walk has not reached yet, and the seed classifier must know
    // every MockData this call emits before it decides a field is seedable.
    // [knownContracts] carries the names emitted by the OTHER roots of the
    // same library (a union root referenced from an entity), whose MockData
    // classes land in the same shared part.
    final contracts = <String>{...knownContracts};
    void collect(ZorphyNodeIr node) {
      if (node.typeParameters.isNotEmpty) return;
      // A foreign node is seeded only through `knownContracts` when its
      // MockData is importable (contract_visibility.dart); naming it here
      // would advertise a MockData this part may not export (e.g. the type is
      // imported with `show`), so a local sibling could be misclassified as
      // seedable against it. Local names are still collected, recursing
      // through foreign nodes so local descendants are not dropped.
      if (localQualNames == null ||
          localQualNames.contains(node.qualifiedName)) {
        contracts.add(node.cleanName);
      }
      for (final child in node.directSubTypes) {
        collect(child);
      }
    }

    collect(root);
    _knownContracts = contracts;
    _interfaceContracts = interfaceContracts;
    void walk(ZorphyNodeIr node) {
      if (node.typeParameters.isNotEmpty) return;
      final local = _localQualNames;
      // Issue #1383: a cross-library node is mocked in its own part; do not
      // emit it here or descend (its local descendants are their own roots).
      if (local != null && !local.contains(node.qualifiedName)) return;
      // #1400: a local abstract root with no local concrete leaf still gets
      // its MockData namespace (throwing); its leaves mock in their own parts.
      if (local != null && !node.isConcreteLeaf && _localLeaves(node).isEmpty) {
        specs.add(_classSpec(node, mockSeeds, fullIr));
        for (final child in node.directSubTypes) {
          walk(child);
        }
        return;
      }
      specs.add(_classSpec(node, mockSeeds, fullIr));
      if (_supportsWireFixtures(node)) {
        specs.add(_wireFixturesClassSpec(node));
      }
      for (final child in node.directSubTypes) {
        walk(child);
      }
    }

    walk(root);
    return _emitter.emitSpecs(specs);
  }

  /// Emits the `<Name>MockData` class for [node] alone.
  ///
  /// A node with subtypes emits the rotation across them, so the caller must
  /// also emit those leaves for the arms to resolve — use [emit] for a whole
  /// hierarchy, or compose the per-node results into one library.
  ///
  /// A GENERIC node emits nothing (an empty string, like
  /// `PolymorphicPatchEmitter.emitRoot` for an unemittable root): there is no
  /// legal declaration to produce, and silently approximating one would hand
  /// the caller source that does not compile.
  String emitForNode(
    ZorphyNodeIr node, {
    Map<String, ZorphyMock> mockSeeds = const {},
    Map<String, String> interfaceContracts = const {},
    Set<String>? localQualNames,
    // #1399: the FULL same-package graph so a non-leaf base whose subtypes
    // are all foreign is stubbed rather than emitting a `fromTrusted` an
    // abstract base does not have.
    PolymorphicIr? fullIr,
  }) {
    if (node.typeParameters.isNotEmpty) return '';
    _localQualNames = localQualNames;
    // Only this node's MockData is emitted, so a field may recurse into this
    // node alone (a self-reference is depth-guarded); a child's MockData is
    // not in this output and must not be named.
    _knownContracts = {node.cleanName};
    _interfaceContracts = interfaceContracts;
    final specs = <Spec>[_classSpec(node, mockSeeds, fullIr)];
    if (_supportsWireFixtures(node)) {
      specs.add(_wireFixturesClassSpec(node));
    }
    return _emitter.emitSpecs(specs);
  }
}
