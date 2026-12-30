part of '../archetype_composer.dart';

extension _ArchetypeNodeHelpers on ArchetypeComposer {
  /// Every concrete leaf BELOW [node], depth-first. Only meaningful for a
  /// hierarchy — a standalone root is its own leaf and never reaches this.
  List<ZorphyNodeIr> _concreteLeaves(ZorphyNodeIr node) {
    final out = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      // Generic nodes (and everything below them) are not emittable: a
      // patch cannot declare their type parameter, and the mock emitter
      // skips the same subtree.
      if (current.typeParameters.isNotEmpty) return;
      if (current.isConcreteLeaf) {
        out.add(current);
        return;
      }
      for (final child in current.directSubTypes) {
        walk(child);
      }
    }

    walk(node);
    return out;
  }

  /// The whole payload of [node] — own fields first, then each ancestor's,
  /// the first declaration of a name winning (a covariant redeclaration keeps
  /// the leaf's narrowed type).
  List<ZorphyFieldIr> _payloadFields(ZorphyNodeIr node) {
    final seen = <String>{};
    final payload = <ZorphyFieldIr>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (seen.add(field.name)) payload.add(field);
      }
    }
    return payload;
  }

  /// IR fields as the `NameTypeClassComment` shape the patch emitter takes,
  /// nullability folded into the type spelling.
  List<NameTypeClassComment> _patchFields(
    List<ZorphyFieldIr> fields,
    PolymorphicIr ir,
  ) => [
    for (final field in fields)
      NameTypeClassComment(
        field.name,
        field.emitsQuestionMark ? '${field.type}?' : field.type,
        '',
        isEnum: field.isEnum,
        enumElementTypes: field.enumElementTypes,
        wireElementTypes: field.wireElementTypes,
        wireInterfaceCodecs: field.wireInterfaceCodecs,
        elementKey: _elementKeyFor(field, ir),
        wireName: field.wireName,
        ignore: field.isIgnored,
        unknownEnumValue: field.unknownEnumValue,
        includeIfNull: field.includeIfNull ?? true,
      ),
  ];

  /// The identity member a `List<E>` field's element type exposes, or `null`
  /// when the element has no stable identity.
  ///
  /// A Zorphy entity with a principal key answers `principalKey`, so the
  /// emitted patch diffs the list with `ListPatchDelta.diffKeyed` instead of
  /// replacing it wholesale (#1001). A list of primitives or an unkeyed
  /// element type keeps the wholesale replacement.
  static String? _elementKeyFor(ZorphyFieldIr field, PolymorphicIr ir) {
    final type = field.type;
    if (!type.startsWith('List<') || !type.endsWith('>')) return null;
    final open = type.indexOf('<');
    if (open < 0) return null;
    final element = type.substring(open + 1, type.length - 1).trim();
    if (element.endsWith('?')) return null;
    final node = ir.nodeFor(element.startsWith(r'$') ? element : '\$$element');
    if (node == null || node.principalKeyFields.isEmpty) return null;
    return 'principalKey';
  }

  /// Whether [node] sits under a generic ancestor (itself included).
  ///
  /// A node under a generic ancestor is pruned WITH that ancestor: the class
  /// emitter, the codec and the mock seeder never declare its surface, so a
  /// field naming it must not be classified as a nested node either.
  bool _underGeneric(ZorphyNodeIr node) {
    if (node.typeParameters.isNotEmpty) return true;
    for (final ancestor in node.superTypes) {
      if (_underGeneric(ancestor)) return true;
    }
    return false;
  }

  /// Every CONCRETE node name whose `<Name>MockData` this composition can seed
  /// into.
  ///
  /// A mock seed may recurse into any of them, whichever root owns the field
  /// and wherever the node sits: the whole graph is resolved together, each
  /// library emits its own nodes' MockData into its own shared part, and a
  /// library that can name the type can import that part. Reading only
  /// [PolymorphicIr.roots] would miss a union root declared in an imported
  /// library (zorphy#1084); the generic-subtree pruning is the same one the
  /// codec applies, so a pruned node is never named.
  ///
  /// [visible] narrows the set to the factories the emitting library can
  /// actually NAME (see [compose]'s `visibleMockContracts`): importing a
  /// library with a `show`/`hide` combinator can expose a node's class while
  /// hiding its MockData, and registering it anyway emits source that cannot
  /// compile.
  ///
  /// [foreign] adds the archetypes declared outside this run whose MockData
  /// the emitting library can name (arrrrny/zorphy#1262): they are not
  /// [PolymorphicIr.nodes], so the [visible] filter above cannot reach them,
  /// and the caller has already checked their visibility.
  Set<String> _mockContracts(
    PolymorphicIr ir,
    Set<String>? visible, {
    Set<String> foreign = const {},
  }) => {
    for (final node in ir.nodes.values)
      if (!_underGeneric(node) &&
          (visible == null || visible.contains(node.cleanName)))
        node.cleanName,
    ...foreign,
  };

  /// The CONCRETE node each directly implemented wire interface resolves to,
  /// for the mock seeder (arrrrny/zorphy#1238).
  ///
  /// A field may be declared with the interface its union root implements
  /// (`SearchResultPriceGraphqlWire`) instead of the root; the root's
  /// `<Root>MockData` is what seeds it, and its value is assignable to the
  /// interface. Only interfaces the parser actually recorded as a field's wire
  /// codec are considered (a node's arbitrary `implements Comparable<int>` is
  /// never a seed target), the same [visible] narrowing as [_mockContracts]
  /// applies, and an interface two nodes implement is dropped rather than
  /// guessed.
  Map<String, String> _mockInterfaceContracts(
    PolymorphicIr ir,
    Set<String>? visible,
  ) {
    final wireInterfaces = <String>{
      for (final node in ir.nodes.values)
        for (final field in node.fields) ...field.wireInterfaceCodecs.values,
    };
    if (wireInterfaces.isEmpty) return const {};
    final contracts = <String, String>{};
    final ambiguous = <String>{};
    for (final node in ir.nodes.values) {
      if (_underGeneric(node)) continue;
      if (visible != null && !visible.contains(node.cleanName)) continue;
      for (final declared in node.declaredInterfaces) {
        final name = declared.split('.').last.trim();
        if (!wireInterfaces.contains(name)) continue;
        final existing = contracts[name];
        if (existing != null && existing != node.cleanName) {
          ambiguous.add(name);
        } else {
          contracts[name] = node.cleanName;
        }
      }
    }
    ambiguous.forEach(contracts.remove);
    return Map.unmodifiable(contracts);
  }

  /// The `@ZorphyMock` hints of [root]'s hierarchy, keyed by field name
  /// (zorphy#1073).
  ///
  /// The emitter's `mockSeeds` map is name-keyed across the whole hierarchy,
  /// so a name carrying two DIFFERENT hints on two nodes is ambiguous: it is
  /// left out of the map and each node's own [ZorphyFieldIr.mockHint] decides.
  Map<String, ZorphyMock> _mockSeedsFor(ZorphyNodeIr root) {
    final seeds = <String, ZorphyMock>{};
    final ambiguous = <String>{};
    for (final node in _walk(root)) {
      for (final field in node.fields) {
        final hint = field.mockHint;
        if (hint == null || ambiguous.contains(field.name)) continue;
        final existing = seeds[field.name];
        if (existing == null) {
          seeds[field.name] = hint;
        } else if (existing.preset != hint.preset ||
            existing.example != hint.example) {
          seeds.remove(field.name);
          ambiguous.add(field.name);
        }
      }
    }
    return seeds;
  }
}
