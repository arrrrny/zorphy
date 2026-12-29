part of '../archetype_composer.dart';

extension _ArchetypeComposeTail on ArchetypeComposer {
  /// The shared codec helpers plus the top-level lens/fields surfaces.
  void _addCodecHelperFragments(
    List<String> fragments, {
    required List<ZorphyNodeIr> codecNodes,
    required Map<String, List<BoundaryField>> payloads,
    required Set<String> knownNodes,
    required PolymorphicIr topLevelIr,
    Set<String>? onlyNodeQualNames,
    required ZorphyEmitter emitter,
  }) {
    if (codecNodes.isNotEmpty) {
      // Intent decoders disable numeric widening (#232), so their `num`
      // fields select `_boundaryAs<num>` rather than `_boundaryDouble`.
      // Tell helper selection which nodes those are: classifying every node
      // with the entity/value configuration would omit `_boundaryAs` from a
      // library whose only numeric field is an intent's (#242 review).
      // Issue #1383: the helper selection must mirror the filtered dispatch
      // (local leaves only), so helpers used solely by cross-library leaves
      // are not emitted into this part (they would be unused_element).
      final helperNodes = onlyNodeQualNames == null
          ? codecNodes
          : codecNodes
                .where((n) => onlyNodeQualNames.contains(n.qualifiedName))
                .toList();
      final noWidenClassNames = {
        for (final node in helperNodes)
          if (node.archetype == ArchetypeKind.intent) node.className,
      };
      fragments.add(
        emitter.emitSpecs(
          BoundaryCodecEmitter.usedHelperSpecs(
            helperNodes,
            payloads,
            additionalNodes: knownNodes,
            noWidenClassNames: noWidenClassNames,
          ),
        ),
      );
      // The `<Name>Lenses` accessor classes are top-level, one per concrete
      // node, emitted once per library after the classes that own the registry
      // field referencing them (ISSUE-0230).
      final lensClasses = const LensEmitter().lensClasses(topLevelIr);
      fragments.add(emitter.emitSpecs(lensClasses));
      // The `<Name>Fields` descriptor classes ride the same seam (issue
      // #247): top-level, one per concrete entity/value node, emitted once
      // per library — they name the node's `copyWith` and the
      // `ZorphyField`/`ZorphyLens` runtime types the owning library imports.
      // The `all` registry in these classes is the arrrrny/zorphy#1372 fix:
      // it is formatted with the consumer's trailing-commas policy so a
      // `preserve` consumer receives the expanded form its gate expects.
      final fieldsClasses = const EntityFieldsGenerator().fieldsClasses(
        topLevelIr,
      );
      fragments.add(emitter.emitSpecs(fieldsClasses));
    }
  }

  /// The top-level descriptor and indexes classes.
  void _addTopLevelSurfaceFragments(
    List<String> fragments,
    EntityDescriptorGenerator descriptorGenerator, {
    required ZorphyEmitter emitter,
  }) {
    // The `_<Entity>Descriptor` classes (issue #251) are top-level, one per
    // emittable entity, emitted once per library after the entity classes that
    // own the `descriptor` registry field referencing them.
    final descriptorClasses = descriptorGenerator.descriptorClasses();
    if (descriptorClasses.isNotEmpty) {
      fragments.add(emitter.emitSpecs(descriptorClasses));
    }

    // The `<Entity>Indexes` registries (issue #996) are top-level too, and
    // follow the descriptors that return them: each holds the declared
    // `ZorphyIndex` constants and the erased component fields they reference.
    final indexesClasses = descriptorGenerator.indexesClasses();
    if (indexesClasses.isNotEmpty) {
      fragments.add(emitter.emitSpecs(indexesClasses));
    }
  }

  /// Intent classes plus their mock fixtures.
  void _addIntentFragments(
    List<String> fragments,
    PolymorphicIr ir,
    List<ZorphyNodeIr> intentRoots,
    Set<String> knownNodes,
    Set<String>? visibleMockContracts, {
    Set<String> foreignMockContracts = const {},
    Set<String>? localQualNames,
    PolymorphicIr? classIr,
    Map<String, Method> resolvePaths = const {},
    Map<String, Field> lensRegistries = const {},
    Map<String, List<Field>> pointerConsts = const {},
    required ZorphyEmitter emitter,
  }) {
    // Intent hierarchies emit their own class surface (see the library doc) —
    // now WITH the validated `fromWire` (#232) and, since #1137, the same
    // equality/`copyWith`/lens/resolver surface the other archetypes get —
    // plus their mock-first fixtures: deterministic `<Intent>MockData` seeds
    // across every concrete leaf and `<Intent>WireFixtures.validMap/
    // corruptMaps`, the same surface every non-intent root already receives.
    // Scope the emitter to the local nodes (arrrrny/zorphy#1447): a
    // cross-library intent leaf is emitted from its own part, not re-emitted
    // here, and the walk dedupes by qualifiedName.
    final intents = IntentEmitter(
      emitter: emitter,
      knownNodes: knownNodes,
      resolvePaths: resolvePaths,
      lensRegistries: lensRegistries,
      pointerConsts: pointerConsts,
      localQualNames: localQualNames,
      classIr: classIr,
    ).emitIntents(ir);
    if (intents.isNotEmpty) fragments.add(intents);
    for (final root in intentRoots) {
      fragments.add(
        MockFixtureEmitter(emitter: emitter).emit(
          root,
          mockSeeds: _mockSeedsFor(root),
          knownContracts: _mockContracts(
            ir,
            visibleMockContracts,
            foreign: foreignMockContracts,
          ),
          interfaceContracts: _mockInterfaceContracts(ir, visibleMockContracts),
          // Scope the mock/fixtures surface to the local nodes too, so a
          // cross-library leaf is not mocked or fixture-referenced into this
          // library's part (arrrrny/zorphy#1447).
          localQualNames: localQualNames,
          fullIr: classIr,
        ),
      );
    }
  }

  /// The typed wire codec tables of every intent/union family (issue #1187).
  ///
  /// Top-level and per family root: the table is a namespace for one static
  /// codec value, scoped like the `<Name>Lenses` accessors above. The local
  /// node filter is the same one the top-level surfaces use, so a cross-library
  /// leaf is mapped only in the part that carries its codec.
  void _addWireCodecTableFragments(
    List<String> fragments,
    PolymorphicIr ir,
    Set<String>? onlyNodeQualNames, {
    required ZorphyEmitter emitter,
  }) {
    final tables = const WireCodecTableEmitter().tableSpecs(
      ir,
      onlyNodeQualNames: onlyNodeQualNames,
    );
    if (tables.isEmpty) return;
    fragments.add(emitter.emitSpecs(tables));
  }

  /// Union matchers and sibling morphing (#231).
  void _addUnionContractFragments(
    List<String> fragments,
    PolymorphicIr ir,
    Map<String, List<PolymorphicField>> ownFields, {
    Set<String>? localQualNames,
    PolymorphicIr? classIr,
    required ZorphyEmitter emitter,
  }) {
    // Issue #231 — the rest of the union contract, unconditional:
    // `when`/`maybeWhen` matchers on the union roots and `changeTo<Sibling>`
    // morphing on every hierarchy with a sibling pair. Neither rides a
    // `generate*` toggle. Scope to the local nodes (arrrrny/zorphy#1447): a
    // union with a cross-library variant withholds its exhaustive `when`, and
    // morphing extensions involving a foreign node are skipped — the foreign
    // side emits in its own part. A `null` scope (hand-built IR) keeps the
    // unconditional behavior.
    final matcher = PolymorphicMatcherEmitter.withEmitter(
      emitter,
      localQualNames: localQualNames,
      classIr: classIr,
    );
    for (final root in ir.roots) {
      final fragment = matcher.emit(root: root, fields: ownFields);
      if (fragment.isNotEmpty) fragments.add(fragment);
    }
    final morphing = PolymorphicMorphingEmitter.withEmitter(
      emitter,
      localQualNames: localQualNames,
      classIr: classIr,
    );
    for (final root in ir.roots) {
      if (root.archetype == ArchetypeKind.intent) continue;
      final fragment = morphing.emit(root: root, fields: ownFields);
      if (fragment.isNotEmpty) fragments.add(fragment);
    }
  }
}

/// Plugin routing and required-import diagnostics (#1461).
extension _ArchetypePluginRouting on ArchetypeComposer {
  /// Routes every emitted [Class] through the registry's typed hooks.
  ///
  /// Dispatch follows the plugin contract: a node name is an archetype class
  /// (union roots additionally through [ZorphyPlugin.transformUnionRoot]); a
  /// `<Node>Patch` goes to [ZorphyPlugin.transformPatch] and a
  /// `_<Node>Descriptor` to [ZorphyPlugin.transformDescriptor]; helper
  /// classes (the sentinel, etc.) are not nodes and pass through untouched.
  List<Spec> Function(List<Spec> specs)? _pluginTransform(
    PluginRegistry registry,
    PolymorphicIr ir,
  ) {
    final contexts = <String, PluginContext>{
      for (final node in ir.nodes.values)
        node.cleanName: pluginContextFromNode(node),
    };
    final nodeNames = contexts.keys.toSet();
    final unionRootNames = {
      for (final node in ir.nodes.values)
        if (node.isUnion && node.isSealedRoot) node.cleanName,
    };

    return (List<Spec> specs) => [
      for (final spec in specs)
        if (spec is Class)
          _routeClass(registry, spec, contexts, nodeNames, unionRootNames)
        else
          spec,
    ];
  }

  Spec _routeClass(
    PluginRegistry registry,
    Class spec,
    Map<String, PluginContext> contexts,
    Set<String> nodeNames,
    Set<String> unionRootNames,
  ) {
    final name = spec.name;
    // Node names win over the patch/descriptor conventions, so a hypothetical
    // archetype literally named `FooPatch` is still an archetype class.
    if (nodeNames.contains(name)) {
      final context = contexts[name]!;
      if (unionRootNames.contains(name)) {
        return registry.transformUnionRoot(
          registry.transformClass(spec, context),
          context,
        );
      }
      return registry.transformClass(spec, context);
    }
    if (name.endsWith('Patch')) {
      final base = name.substring(0, name.length - 'Patch'.length);
      if (nodeNames.contains(base)) {
        return registry.transformPatch(spec, contexts[base]!);
      }
    }
    if (name.startsWith('_') && name.endsWith('Descriptor')) {
      final base = name.substring(1, name.length - 'Descriptor'.length);
      if (nodeNames.contains(base)) {
        return registry.transformDescriptor(spec, contexts[base]!);
      }
    }
    return spec; // helper class — not an archetype surface
  }

  /// Prepends a diagnostic comment per required import the owning library
  /// does not provide (#1461).
  String _withImportDiagnostics(
    String output, {
    required PluginRegistry registry,
    required PolymorphicIr ir,
    required Set<String> providedImportUris,
  }) {
    final missing = <String>{};
    for (final node in ir.nodes.values) {
      final context = pluginContextFromNode(node);
      for (final plugin in registry.plugins) {
        for (final directive in plugin.requiredImports(context)) {
          if (!providedImportUris.contains(directive.url)) {
            missing.add(
              'plugin ${plugin.runtimeType} requires import '
              "'${directive.url}', which the owning library does not "
              'import; a zorphy part file cannot carry imports — add the '
              'import to the source library if the generated code needs it.',
            );
          }
        }
      }
    }
    if (missing.isEmpty) return output;
    final header = missing
        .map((m) => '// zorphy plugin diagnostic: $m')
        .join('\n');
    return '$header\n\n$output';
  }
}
