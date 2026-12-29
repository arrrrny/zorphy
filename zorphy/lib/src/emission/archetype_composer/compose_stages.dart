part of '../archetype_composer.dart';

extension _ArchetypeComposeStages on ArchetypeComposer {
  /// The clean names of every non-generic node the codec can address.
  ///
  /// [visibleNodeNames] narrows that to the names the composed library can
  /// actually address: a node whose name an import combinator hides, or that a
  /// same-named local declaration shadows, must not lend its name to a field.
  /// A field matching such a name would be emitted as a nested node and call a
  /// `toWire`/`fromWire` the field's real type does not declare. `null` means
  /// no filter (a hand-built IR has no library to resolve against).
  Set<String> _resolveKnownNodes(
    PolymorphicIr ir,
    List<ZorphyNodeIr> codecRoots, [
    Set<String>? visibleNodeNames,
  ]) {
    final knownNodes = <String>{};
    bool addressable(ZorphyNodeIr node) =>
        visibleNodeNames == null || visibleNodeNames.contains(node.cleanName);
    if (codecRoots.isNotEmpty) {
      // Every emitted class IS a codec node now (#232): the non-intent
      // hierarchies carry the codec's `fromWire`/`toWire`, and the intent
      // hierarchies carry `IntentEmitter`'s own `toWire` plus the `fromWire`
      // it emits through the shared codec — so an intent-typed field decodes
      // and encodes through the intent's boundary surface instead of
      // travelling as an unvalidated raw wire value. Generic-subtree nodes
      // are excluded for the fail-closed reason documented on the pruned
      // set: the codec emits no `fromWire` for them (static members cannot
      // reference class type parameters), so a field naming one must not
      // classify as a nested node either.
      knownNodes.addAll(<String>{
        for (final node in ir.nodes.values)
          if (!_underGeneric(node) && addressable(node)) node.cleanName,
      });
      // A composed field may not NAME a pruned node: with the name absent
      // from [knownNodes] the codec would classify the field as a scalar and
      // write the raw object onto the wire — silently, because nothing fails
      // to compile. Refuse the generation loudly instead, the way the patch
      // surface refuses a root with no concrete subtypes.
      final prunedNames = <String>{
        for (final node in ir.nodes.values)
          if (_underGeneric(node)) node.cleanName,
      };
      for (final root in codecRoots) {
        for (final node in _walk(root)) {
          for (final field in node.fields) {
            if (prunedNames.contains(_wireTypeBase(field.type))) {
              throw ArgumentError.value(
                field.type,
                '${node.cleanName}.${field.name}',
                '${_wireTypeBase(field.type)} sits inside a generic subtree '
                    'the composer does not emit a codec for, so the codec has '
                    'no wire surface for it. Narrow the field to a non-generic '
                    'type or move it out of the composed hierarchy.',
              );
            }
          }
        }
      }
    }

    return knownNodes;
  }

  /// [ir] scoped to the locally-emitted nodes when a filter is given (#278).
  PolymorphicIr _topLevelIr(PolymorphicIr ir, Set<String>? onlyNodeQualNames) {
    final topLevelIr = onlyNodeQualNames == null
        ? ir
        : PolymorphicIr(
            nodes: Map.unmodifiable({
              for (final entry in ir.nodes.entries)
                if (onlyNodeQualNames.contains(entry.key))
                  entry.key: entry.value,
            }),
            roots: ir.roots,
            diagnostics: ir.diagnostics,
          );
    return topLevelIr;
  }

  /// Refuses top-level generated names that collide with a local model class.
  void _assertNoTopLevelNameCollisions(
    PolymorphicIr topLevelIr,
    PolymorphicIr ir,
    Set<String>? onlyNodeQualNames,
  ) {
    // A concrete leaf's `copyWith` getter names a top-level
    // `<Class>CopyWith` interface (issue #432). That interface is a top-level
    // declaration, so its name must not collide with a model class emitted in
    // the SAME library: a model literally named `$TaskCopyWith` beside `$Task`
    // cleans to `TaskCopyWith` — the exact name `$Task`'s interface takes — and
    // the library fails `duplicate_definition` (review finding on #436). Refuse
    // generation loudly, the way the pruned-field check above does, instead of
    // emitting a library that cannot compile. Scoped to the locally-emitted
    // nodes (`topLevelIr`), so a cross-library base's name in another library
    // is not counted here.
    final localModelNames = <String>{
      for (final node in topLevelIr.nodes.values) node.cleanName,
    };
    // Build the candidate leaf set from the SAME walk the class emitter uses —
    // `emittableLeaves` per non-intent root — intersected with the locally
    // emitted nodes (`topLevelIr`). A leaf the emitter prunes (a non-generic
    // child of a generic root, rejected by `isEmittableChild`) never emits its
    // `<Name>CopyWith` interface, so its name cannot collide with a local
    // model; running the guard over every IR leaf would reject a library that
    // generated before this change (review finding on #437).
    final emittedLeafQualNames = <String>{
      for (final root in ir.roots) ..._copyWithLeafQualNames(root),
    };
    for (final node in topLevelIr.nodes.values) {
      if (!emittedLeafQualNames.contains(node.qualifiedName)) continue;
      final interfaceName = '${node.cleanName}CopyWith';
      if (localModelNames.contains(interfaceName)) {
        throw ArgumentError.value(
          node.cleanName,
          'copyWith interface',
          'the generated `$interfaceName` interface collides with a model '
              'class of the same name in this library, so the library would '
              'not compile (duplicate_definition). Rename the model so no '
              'class is named `<OtherClass>CopyWith`.',
        );
      }
    }
    // The `<Entity>Indexes` registry (issue #996) is a top-level class emitted
    // once per indexed entity root. A model class of the same name in this
    // library would be a `duplicate_definition` in the generated output.
    for (final node in topLevelIr.nodes.values) {
      if (node.archetype != ArchetypeKind.entity) continue;
      if (node.superTypes.isNotEmpty || node.typeParameters.isNotEmpty) {
        continue;
      }
      if (node.indexes.isEmpty) continue;
      final registryName = '${node.cleanName}Indexes';
      if (localModelNames.contains(registryName)) {
        throw ArgumentError.value(
          node.cleanName,
          'indexes registry',
          'the generated `$registryName` class collides with a model class '
              'of the same name in this library, so the library would not '
              'compile (duplicate_definition). Rename the model so no class '
              'is named `<OtherClass>Indexes`.',
        );
      }
    }
    // The `<Root>WireCodecs` table (issue #1187) is the third generated
    // top-level class: one per codec family root. A model class of the same
    // name in this library is the same `duplicate_definition`, so it is
    // guarded with the emitter's own root selection instead of a copy of it.
    for (final tableName in const WireCodecTableEmitter().tableClassNames(
      ir,
      onlyNodeQualNames: onlyNodeQualNames,
    )) {
      if (!localModelNames.contains(tableName)) continue;
      throw ArgumentError.value(
        tableName,
        'wire codec table',
        'the generated `$tableName` class collides with a model class of '
            'the same name in this library, so the library would not compile '
            '(duplicate_definition). Rename the model so no class is named '
            '`<OtherClass>WireCodecs`.',
      );
    }
  }

  /// The leaves of [root] that emit a top-level `<Name>CopyWith` interface,
  /// so they participate in the top-level name-collision guard.
  ///
  /// Every concrete intent leaf emits one (issue #1137) and is collected
  /// through the intent walk; every other archetype keeps its pre-#1137
  /// `emittableLeaves` set. The two branches must stay separate: an `else`
  /// written onto the inner `isConcreteLeaf` test silently drops every
  /// non-intent leaf from the guard.
  Iterable<String> _copyWithLeafQualNames(ZorphyNodeIr root) sync* {
    if (root.archetype == ArchetypeKind.intent) {
      for (final node in _walk(root)) {
        if (node.isConcreteLeaf) yield node.qualifiedName;
      }
      return;
    }
    for (final leaf
        in root.isConcreteLeaf
            ? [root]
            : PolymorphicClassEmitter.emittableLeaves(root)) {
      yield leaf.qualifiedName;
    }
  }

  /// Whether any emitted leaf carries a nullable/dynamic field, so the
  /// library needs the `_sentinel` declaration.
  bool _needsSentinel(
    PolymorphicIr ir,
    Map<String, List<PolymorphicField>> ownFields,
  ) {
    // `_sentinel` backs the leaf `copyWith` clear-a-nullable-field path. It
    // is a library-level declaration, so it is emitted only when some
    // emitted leaf's payload actually carries a nullable field — otherwise
    // it is an `unused_element` warning in a consumer whose fields are all
    // non-nullable.
    var needsSentinel = false;
    for (final root in ir.roots) {
      // An intent's `copyWith` carrier takes the same sentinel for its
      // nullable/dynamic payload fields (issue #1137), so it participates in
      // the decision exactly like a non-intent hierarchy. The intent emitter
      // walks the subtree WITHOUT the generic-node pruning `_walk` applies
      // (a generic leaf still gets a carrier), so the decision must read the
      // same unpruned leaf set: `allConcreteLeaves` plus the root itself when
      // it is a leaf. A pruned walk here omits the carrier's `_sentinel`
      // reference and the library fails to compile.
      final leaves = root.archetype == ArchetypeKind.intent
          ? [if (root.isConcreteLeaf) root, ...root.allConcreteLeaves]
          : [
              if (root.isConcreteLeaf)
                root
              else
                ...PolymorphicClassEmitter.emittableLeaves(root),
            ];
      for (final leaf in leaves) {
        // The sentinel backs a leaf `copyWith` only for the fields that leaf
        // actually emits — its EFFECTIVE set after same-name overrides, where
        // the leaf's own declaration replaces an inherited one. Scanning every
        // ancestor field would force the declaration for a hierarchy whose only
        // nullable/dynamic field is overridden by a non-nullable leaf field,
        // leaving an unreferenced `_sentinel` (`unused_element`) in the library
        // (review finding on #435). Mirror `_withInheritedFields`: farthest
        // ancestor first, nearer overwriting farther, the leaf's own last.
        final effectiveFields = <String, PolymorphicField>{};
        for (final owner in leaf.superTypes.reversed) {
          for (final field
              in ownFields[nodeMapKey(owner)] ?? const <PolymorphicField>[]) {
            if (leaf.isComputedMember(field.name)) continue;
            effectiveFields[field.name] = field;
          }
        }
        for (final field
            in ownFields[nodeMapKey(leaf)] ?? const <PolymorphicField>[]) {
          effectiveFields[field.name] = field;
        }
        // A plain `dynamic` field also backs the sentinel: it admits null
        // even without a source `?`, and `copyWith` gives it the same
        // three-way clear/keep semantics as a nullable field (#433).
        final hasNullable = effectiveFields.values.any(
          (field) =>
              field.isNullable || PolymorphicClassEmitter.isDynamicField(field),
        );
        if (hasNullable) {
          needsSentinel = true;
          break;
        }
      }
      if (needsSentinel) break;
    }
    return needsSentinel;
  }
}
