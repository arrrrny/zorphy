/// Emit stage: the public entry points that turn a node into patch source.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

extension PolymorphicClassEmitStage on PolymorphicClassEmitter {
  /// Emits the whole hierarchy under [root] as one formatted source string.
  ///
  /// [fields] is keyed by a node's `className` (`$UiNode`), matching
  /// [ZorphyNodeIr.className] — the declared identifier, prefixes included.
  /// A node absent from [fields] is emitted with no fields of its own; nodes
  /// with no fields at all (a marker root) are still emitted as valid sealed
  /// classes.
  ///
  /// Every node of the hierarchy is emitted in depth-first pre-order: the root
  /// first, then each subtree — the order a reader expects and the order a
  /// deterministic golden test needs.
  ///
  /// [extraMethods] is keyed by `className` too: members another emitter owns
  /// (the boundary codec's `fromWire`/`toWire`, #223) that must live INSIDE
  /// the emitted classes. They are appended after the value methods, on both
  /// the leaf and the dispatch branches.
  ///
  /// [includeSentinelDeclarations] prepends the library-private [_sentinel]
  /// declarations. They are ONE-per-library: a caller composing SEVERAL
  /// hierarchies into one part passes `true` for the first and `false` for
  /// the rest, or the duplicate declarations are a compile error (#223).
  String emit({
    required ZorphyNodeIr root,
    required Map<String, List<PolymorphicField>> fields,
    Map<String, List<Method>> extraMethods = const {},
    Map<String, List<Field>> extraFields = const {},
    bool includeSentinelDeclarations = true,
    Set<String>? localQualNames,
  }) {
    final specs = <Spec>[];
    // The parent comes from the TRAVERSAL, not from `node.superTypes`: the
    // hierarchy the emitter is walking is the authority on "nearest sealed
    // ancestor", and a caller's superTypes list may be a subset of it.
    //
    // The ROOT's walk is seeded with its own resolved `superTypes` (issue
    // #278): a cross-library leaf emitted as its own library's root still
    // `extends` the base generated in the other library. A normal hierarchy
    // root has empty `superTypes`, so this seed is empty there and the
    // traversal stays the sole authority for every descendant.
    void walk(ZorphyNodeIr node, List<ZorphyNodeIr> ancestors) {
      // Issue #1383: when a locality filter is active (a per-library part
      // emits only the classes its own library declares), a cross-library
      // node is NOT re-emitted here and is not descended into — its
      // locally-declared descendants are emitted as their own roots by the
      // composer. The root being emitted is always local, so this only
      // prunes cross-library descendants (and their subtrees) from the part.
      if (localQualNames != null &&
          !localQualNames.contains(node.qualifiedName)) {
        return;
      }
      // A composite identity's key TYPE is declared once, on the hierarchy
      // root, as a record typedef in component order (zorphy#997). Every node
      // below the root parameterizes `ZorphyEntityBase` with the same name, so
      // the record is the hierarchy's single identity type.
      if (node.isSealedRoot &&
          node.archetype == ArchetypeKind.entity &&
          node.principalKeyFields.length > 1) {
        specs.add(_keyTypeDef(node, fields));
      }
      // A concrete leaf's inherited-field union is needed by BOTH the class
      // spec and its carrier pair, so compute it once here and hand it to each
      // (review finding on #436: the union was built twice per leaf).
      final allFields = node.isConcreteLeaf
          ? _withInheritedFields(
              node,
              fields[node.className] ?? const <PolymorphicField>[],
              fields,
            )
          : null;
      specs.add(
        _classSpec(
          node,
          fields,
          ancestors,
          extraMethods: extraMethods[node.className] ?? const [],
          extraFields: extraFields[node.className] ?? const [],
          allFields: allFields,
        ),
      );
      // A concrete leaf's `copyWith` getter names its carrier pair, so the
      // pair is emitted right after the leaf (issue #432).
      if (node.isConcreteLeaf) {
        specs.addAll(
          copyWithCarrierSpecs(node, allFields!, ownFieldsByClass: fields),
        );
      } else if (localQualNames != null &&
          node.directSubTypes.isNotEmpty &&
          localQualNames.contains(node.qualifiedName)) {
        // Issue #1383: an abstract interior/root's `CopyWith` INTERFACE must
        // exist in the part that declares it, because a cross-library leaf's
        // `CopyWith` implements it. Emit the interface only — not the carrier
        // impl, which would call the abstract root's non-existent
        // `fromTrusted`. Same-lib hierarchies emit these through their
        // full-subtree emission, so scoped to the locality-filtered path.
        specs.addAll(
          copyWithCarrierSpecs(
            node,
            _withInheritedFields(
              node,
              fields[node.className] ?? const <PolymorphicField>[],
              fields,
            ),
            ownFieldsByClass: fields,
          ).take(1),
        );
      }
      for (final child in node.directSubTypes) {
        // Issue #231: a child is pruned only when it cannot NAME its parent —
        // a generic parent needs every type parameter bound in the `extends`
        // clause, and the child binds them with its own parameters, so the
        // arities must match. A matching-arity child is emitted WITH its type
        // parameters (`class SliceData<T> extends AsyncSlice<T>`); a
        // non-matching one (and its subtree) stays pruned, because the parent
        // class it would extend does not exist in the generated library.
        if (!PolymorphicClassEmitter.isEmittableChild(child, node)) continue;
        walk(child, [node, ...ancestors]);
      }
    }

    walk(root, root.superTypes);
    return _emitter.emitSpecs([
      if (includeSentinelDeclarations) ..._sentinelDeclarations(),
      ...specs,
    ]);
  }

  /// Emits a single node, without its subtree or its ancestors.
  ///
  /// Useful for a caller that owns the traversal (a generator visiting one
  /// class element at a time) and for a test that pins one class's shape.
  /// Because no ancestors are supplied, the emitted class has no `extends`
  /// and no inherited fields: use [emit] whenever the hierarchy matters.
  ///
  /// The returned source is self-contained: it declares the [_sentinel]
  /// constant and its [_sentinelType] class so a node with a nullable field
  /// compiles on its own. Both are library-private, so a caller that combines
  /// SEVERAL [emitNode] fragments into ONE library must emit those two
  /// declarations once, not once per fragment — emit them from a single node
  /// (or call [emit]) and concatenate only the class specs of the rest.
  String emitNode({
    required ZorphyNodeIr node,
    required List<PolymorphicField> fields,
  }) {
    return _emitter.emitSpecs([
      ..._sentinelDeclarations(),
      if (node.isSealedRoot &&
          node.archetype == ArchetypeKind.entity &&
          node.principalKeyFields.length > 1)
        _keyTypeDef(node, {node.className: fields}),
      _classSpec(node, {node.className: fields}, const []),
      if (node.isConcreteLeaf)
        ...copyWithCarrierSpecs(node, fields, includeSuperInterface: false),
    ]);
  }
}
