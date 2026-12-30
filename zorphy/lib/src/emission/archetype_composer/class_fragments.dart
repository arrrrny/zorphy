part of '../archetype_composer.dart';

extension _ArchetypeClassFragments on ArchetypeComposer {
  /// The class, patch and mock fragments of every non-intent hierarchy.
  List<String> _classFragments({
    required PolymorphicIr ir,
    required PolymorphicIr? classIr,
    required Set<String>? onlyNodeQualNames,
    required Map<String, List<PolymorphicField>> ownFields,
    required Map<String, List<BoundaryField>> payloads,
    required Set<String> knownNodes,
    required BoundaryCodecEmitter codec,
    required Map<String, Method> resolvePaths,
    required Map<String, Field> lensRegistries,
    required Map<String, Field> descriptorFields,
    required Map<String, List<Field>> pointerConsts,
    required JsonPointerEmitter pointerEmitter,
    required Set<String>? visibleMockContracts,
    required Set<String> foreignMockContracts,
    required bool needsSentinel,
    Set<String>? localQualNames,
    required ZorphyEmitter emitter,
  }) {
    final fragments = <String>[];
    var firstRoot = true;
    for (final root in ir.roots) {
      // Intents emit their own class surface through [IntentEmitter] below.
      if (root.archetype == ArchetypeKind.intent) continue;
      final extraMethods = <String, List<Method>>{};
      final extraFields = <String, List<Field>>{};
      // `_walkCodec` yields every node that receives a codec — generic nodes
      // included since ZRP-009 (#272). The lens / resolver / descriptor maps
      // are keyed by className and stay null for a generic node (those
      // surfaces are still fail-closed on generics), so only the codec methods
      // are added for one.
      for (final node in _walkCodec(root)) {
        // Issue #310 (review finding): the compat aliases `fromJson`/`toJson`
        // must not collide with a user member of the same name forwarded by
        // `PolymorphicClassEmitter._emitUserMembers` onto a union root. A
        // collision is either `duplicate_definition` (two statics) or
        // `conflicting_static_and_instance` (a user static `toJson` against
        // the generated instance `toJson()`), breaking libraries that compile
        // today. Follow the #271 §3.4 convention — the author's own member
        // always survives — so the GENERATED alias yields here. Apply the same
        // rule to both aliases; `fromWire`/`toWire` are reserved names and are
        // deliberately left untouched.
        final userMemberNames = {
          for (final member in node.userMembers) member.name,
        };
        final methods = <Method>[
          ...codec
              .emitJsonAliases(
                node,
                payloads,
                additionalNodes: knownNodes,
                fullIr: classIr,
              )
              .where(
                (m) =>
                    (m.name != 'fromJson' && m.name != 'toJson') ||
                    !userMemberNames.contains(m.name),
              ),
        ];
        final resolvePath = resolvePaths[nodeMapKey(node)];
        if (resolvePath != null) methods.add(resolvePath);
        extraMethods[nodeMapKey(node)] = methods;
        final registry = lensRegistries[node.className];
        if (registry != null) extraFields[nodeMapKey(node)] = [registry];
        final descriptor =
            descriptorFields[nodeMapKey(node)] ??
            descriptorFields[node.className];
        if (descriptor != null) {
          extraFields[nodeMapKey(node)] = [
            ...extraFields[nodeMapKey(node)] ?? const [],
            descriptor,
          ];
        }
        // The per-field pointer constants (arrrrny/zorphy#802) append LAST so
        // neither the lens registry nor the descriptor assignment above drops
        // them.
        final pointerConst = pointerConsts[nodeMapKey(node)];
        if (pointerConst != null) {
          extraFields[nodeMapKey(node)] = [
            ...extraFields[nodeMapKey(node)] ?? const [],
            ...pointerConst,
          ];
        }
      }
      // #1399: emit from the FULL-graph root (so cross-library children are
      // visible to the modifier) but emit only local nodes. The extraMethods /
      // extraFields / fields maps are className-keyed and closure-correct for
      // the local classes; only the MODIFIER needs the full graph.
      final emitRoot = classIr?.nodes[root.qualifiedName] ?? root;
      fragments.add(
        PolymorphicClassEmitter.withEmitter(emitter).emit(
          root: emitRoot,
          fields: ownFields,
          extraMethods: extraMethods,
          extraFields: extraFields,
          // Issue #1383: emit only this library's locally-declared nodes; a
          // cross-library descendant is emitted in its own part, not here.
          localQualNames: localQualNames,
          // The `_sentinel` declarations are one-per-library: only the first
          // hierarchy carries them, or the duplicates are a compile error.
          includeSentinelDeclarations: firstRoot && needsSentinel,
          onlyNodeQualNames: onlyNodeQualNames,
        ),
      );
      firstRoot = false;
      // The patch and mock surfaces stay fail-closed on a generic root:
      // no patch can name its type parameter, and the mock emitter skips
      // generic nodes anyway.
      if (root.typeParameters.isEmpty) {
        if (root.archetype == ArchetypeKind.entity ||
            root.archetype == ArchetypeKind.state) {
          fragments.add(
            _emitEntityPatches(
              root,
              ir,
              emitter: emitter,
              nodeTypes: knownNodes,
              pointerConstNames: pointerEmitter.pointerConstNames(),
              localQualNames: localQualNames,
            ),
          );
        }
        fragments.add(
          MockFixtureEmitter(emitter: emitter).emit(
            root,
            mockSeeds: _mockSeedsFor(root),
            knownContracts: _mockContracts(
              ir,
              visibleMockContracts,
              foreign: foreignMockContracts,
            ),
            interfaceContracts: _mockInterfaceContracts(
              ir,
              visibleMockContracts,
            ),
            localQualNames: localQualNames,
            fullIr: classIr,
          ),
        );
      }
    }
    return fragments;
  }
}
