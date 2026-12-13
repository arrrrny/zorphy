/// Entity discovery: classes, annotations and hierarchies.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

/// Variables, parameters and fields declared with a zorphy type, mapped to
/// that type's name. The type is needed to rewrite a typed instance's
/// `fromJson` into the static `Type.fromWire(...)` call (#238).
Map<String, String> _zorphyVariables(CompilationUnit unit, Set<String> types) {
  final names = <String, String>{};
  unit.visitChildren(_TypedVariableVisitor(types, names));
  return names;
}

/// Rewrites the `@Zorphy` / `@Zorphy2` / `@ZorphySealed` class annotations.
void _collectAnnotations(
  CompilationUnit unit,
  Map<String, ClassDeclaration> classes,
  Map<String, _TypedefAlias> typedefs,
  Set<String> knownTypes,
  Set<String> knownEntityRoots,
  Map<String, List<String>> inheritanceEdges,
  List<_Span> spans,
) {
  final entityClasses = _entityClasses(
    classes,
    typedefs,
    knownTypes,
    knownEntityRoots,
    inheritanceEdges,
  );
  for (final declaration in unit.declarations) {
    if (declaration is! ClassDeclaration) continue;
    for (final meta in declaration.metadata) {
      final name = meta.name.name;
      String? replacement;
      if (name == 'Zorphy' || name == 'Zorphy2') {
        final hasId = entityClasses.contains(
          declaration.namePart.typeName.lexeme,
        );
        if (hasId) {
          replacement = '@ZorphyEntity(principalKey: #id)';
        } else if (_hasExplicitSubTypes(meta)) {
          // A v2 union base declares its variants through `explicitSubTypes:`
          // (#961). Without a usable identity it is a union, not a value.
          replacement = '@ZorphyUnion()';
        } else {
          replacement = '@ZorphyValue()';
        }
      } else if (name == 'ZorphySealed') {
        replacement = '@ZorphyUnion()';
      }
      if (replacement != null) {
        spans.add(_Span(meta.offset, meta.end, replacement));
      }
    }
  }
}

/// Whether [meta] carries an `explicitSubTypes:` argument.
///
/// v2 expressed a sealed union base by listing its variants this way; v3
/// names the base `@ZorphyUnion()` instead.
bool _hasExplicitSubTypes(Annotation meta) {
  final arguments = meta.arguments?.arguments;
  if (arguments == null) return false;
  for (final argument in arguments) {
    if (argument is NamedArgument &&
        argument.name.lexeme == 'explicitSubTypes') {
      return true;
    }
  }
  return false;
}

/// Class names that migrate to `@ZorphyEntity`, decided per LINKED
/// HIERARCHY rather than per class.
///
/// The v3 resolver rejects a subtype whose archetype differs from a
/// declared parent's (ZORPHY_E002), so one class with an unusable identity
/// (nullable, a bare type parameter, ...) takes every class the resolver
/// links to it with it. `@ZorphyUnion` lowers to the value archetype, so
/// Union and Value members may share a hierarchy; only an entity-vs-value
/// mix is rejected. A hierarchy therefore stays entities only when EVERY
/// linked member has a usable identity (zorphy #966).
///
/// Nodes are the classes that can carry an archetype: a local class with a
/// v2 annotation, or a whole-tree name the first pass knows
/// ([knownTypes]/[knownEntityRoots]). An unannotated class the resolver
/// never links (e.g. a plain base) therefore cannot demote an annotated
/// child. [inheritanceEdges] supplies the cross-file parent/child links.
Set<String> _entityClasses(
  Map<String, ClassDeclaration> classes,
  Map<String, _TypedefAlias> typedefs,
  Set<String> knownTypes,
  Set<String> knownEntityRoots,
  Map<String, List<String>> inheritanceEdges,
) {
  bool isNode(String name) {
    final local = classes[name];
    if (local != null) return _hasV2Annotation(local);
    if (knownEntityRoots.contains(name) || knownTypes.contains(name)) {
      return true;
    }
    // `knownTypes` carries generated names (`Entity` for `$Entity`); the
    // hierarchy maps use declaration names.
    return name.startsWith(r'$') && knownTypes.contains(name.substring(1));
  }

  final nodes = <String>{
    ...classes.keys,
    ...knownEntityRoots,
    ...inheritanceEdges.keys,
    for (final parents in inheritanceEdges.values) ...parents,
  }.where(isNode).toSet();

  final adjacency = <String, Set<String>>{};

  /// The nearest linked archetype nodes at or above [name].
  ///
  /// The v3 resolver links a class to its NEAREST ARCHETYPE-ANNOTATED
  /// ancestor across the full supertype chain, so an unannotated
  /// intermediate (`$Child extends Mid`, `Mid extends $Base`) cannot split
  /// one hierarchy into two components (zorphy #968).
  Set<String> nearestNodes(String name, Set<String> seen) {
    if (nodes.contains(name)) return <String>{name};
    if (!seen.add(name)) return const <String>{};
    final nearest = <String>{};
    final local = classes[name];
    if (local != null) {
      for (final parent in _superTypeNames(local)) {
        nearest.addAll(nearestNodes(parent, seen));
      }
    }
    for (final parent in inheritanceEdges[name] ?? const <String>[]) {
      nearest.addAll(nearestNodes(parent, seen));
    }
    return nearest;
  }

  void link(String child, String parent) {
    if (!nodes.contains(child)) return;
    for (final node in nearestNodes(parent, <String>{})) {
      (adjacency[child] ??= <String>{}).add(node);
      (adjacency[node] ??= <String>{}).add(child);
    }
  }

  for (final entry in classes.entries) {
    for (final parent in _superTypeNames(entry.value)) {
      link(entry.key, parent);
    }
  }
  for (final entry in inheritanceEdges.entries) {
    for (final parent in entry.value) {
      link(entry.key, parent);
    }
  }

  final hasId = <String, bool>{
    for (final node in nodes)
      node:
          !_isSealed(node, classes) &&
          _hasId(
            node,
            classes,
            knownEntityRoots,
            inheritanceEdges,
            typedefs,
            <String>{},
          ),
  };

  final entityClasses = <String>{};
  final seen = <String>{};
  for (final start in nodes) {
    if (!seen.add(start)) continue;
    final component = <String>[start];
    final pending = <String>[start];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      for (final next in adjacency[node] ?? const <String>{}) {
        // `continue` on the ALREADY-SEEN side, not `if (seen.add(...))`:
        // the walk's only guard has to be a shape whose inversion stops the
        // loop instead of feeding it. Inverting this one skips every
        // neighbour, so the component stays at its start; inverting
        // `if (seen.add(next)) { ... }` re-pushes every visited neighbour
        // forever, which grew `pending`/`component` until the host ran out
        // of memory (zorphy#1012: the shard that killed its runner, exit 143,
        // five attempts in a row).
        if (!seen.add(next)) continue;
        component.add(next);
        pending.add(next);
      }
      // A walk cannot legitimately hold more nodes than the graph has. A
      // guard broken by a mutation, or by input this was never built for,
      // must fail HERE — fast and with a name — never by consuming the host.
      if (component.length > nodes.length) {
        throw StateError(
          'hierarchy walk expanded to ${component.length} nodes; '
          'the graph has ${nodes.length}',
        );
      }
    }
    if (component.every((node) => hasId[node] ?? false)) {
      entityClasses.addAll(component);
    }
  }
  return entityClasses;
}
