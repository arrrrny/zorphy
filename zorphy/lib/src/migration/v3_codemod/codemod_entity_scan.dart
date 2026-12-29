/// Entity discovery: classes, annotations and hierarchies.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

/// Rewrites the `@Zorphy` / `@Zorphy2` / `@ZorphySealed` class annotations.
///
/// A prefixed spelling (`@z.Zorphy2`) is matched by its last segment
/// (`_annotationName`), so the import prefix does not hide the annotation
/// (issue #1460). A v2 base carrying `explicitSubTypes:` is a UNION and keeps
/// its variants (`@ZorphyUnion(explicitSubTypes: [...])`) instead of being
/// dropped to an entity or a bare union; an entity subtype omits the redundant
/// `principalKey:` because it inherits the key from its acyclic root (issue
/// #1460).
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
      final name = _annotationName(meta);
      final prefix = _annotationPrefix(meta); // preserve the import prefix
      String? replacement;
      if (name == 'Zorphy' || name == 'Zorphy2') {
        final explicitSubTypes = _explicitSubTypesSource(meta);
        if (explicitSubTypes != null) {
          replacement =
              '@${prefix}ZorphyUnion(explicitSubTypes: $explicitSubTypes)';
        } else if (entityClasses.contains(
          declaration.namePart.typeName.lexeme,
        )) {
          replacement = _entityReplacement(
            declaration,
            classes,
            entityClasses,
            prefix,
          );
        } else {
          replacement = '@${prefix}ZorphyValue()';
        }
      } else if (name == 'ZorphySealed') {
        final explicitSubTypes = _explicitSubTypesSource(meta);
        replacement = explicitSubTypes != null
            ? '@${prefix}ZorphyUnion(explicitSubTypes: $explicitSubTypes)'
            : '@${prefix}ZorphyUnion()';
      }
      if (replacement != null) {
        spans.add(_Span(meta.offset, meta.end, replacement));
      }
    }
  }
}

/// The source text of a v2 annotation's `explicitSubTypes:` argument, or null
/// when the annotation does not carry one.
String? _explicitSubTypesSource(Annotation meta) {
  for (final argument in meta.arguments?.arguments ?? const <Argument>[]) {
    if (argument is NamedArgument &&
        argument.name.lexeme == 'explicitSubTypes') {
      // The argument source is `explicitSubTypes: <value>`; keep the value so
      // the union carries its variants (issue #1460).
      final text = argument.toSource();
      const prefix = 'explicitSubTypes:';
      if (text.startsWith(prefix)) return text.substring(prefix.length).trim();
      return text;
    }
  }
  return null;
}

/// The v3 replacement for an entity class: `@ZorphyEntity(principalKey: #id)`
/// on a root, or a bare `@ZorphyEntity()` on a subtype that inherits the key
/// from its acyclic root.
String _entityReplacement(
  ClassDeclaration declaration,
  Map<String, ClassDeclaration> classes,
  Set<String> entityClasses,
  String prefix,
) {
  if (_omitsPrincipalKey(declaration, classes, entityClasses)) {
    return '@${prefix}ZorphyEntity()';
  }
  return '@${prefix}ZorphyEntity(principalKey: #id)';
}

/// The name of [name]'s extends clause, or null.
String? _extendsSuper(String name, Map<String, ClassDeclaration> classes) {
  final declaration = classes[name];
  final extendsClause = declaration?.extendsClause;
  return extendsClause?.superclass.name.lexeme;
}

/// Whether [declaration] is an entity subtype that inherits its root's
/// principal key: it has an entity ancestor reached through `extends` that
/// terminates in a root without cycling back to it. A cyclic hierarchy has no
/// acyclic root, so every member keeps its explicit key (the existing
/// cyclic-hierarchy expectation).
bool _omitsPrincipalKey(
  ClassDeclaration declaration,
  Map<String, ClassDeclaration> classes,
  Set<String> entityClasses,
) {
  final name = declaration.namePart.typeName.lexeme;
  final path = <String>{name};
  var current = name;
  while (true) {
    final parent = _extendsSuper(current, classes);
    if (parent == null) {
      // No entity superclass above the current node. If the walk moved at
      // least one hop, we reached an acyclic root -> inherit -> omit.
      return current != name && entityClasses.contains(current);
    }
    if (path.contains(parent)) return false; // cycle back: keep the key
    path.add(parent);
    current = parent;
  }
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
    // `knownTypes` carries generated names (`Entity` for `$Entity`,
    // `PaymentMethod` for `$$PaymentMethod`); the hierarchy maps use
    // declaration names, so strip EVERY leading `$` before matching — a single
    // `$` left the `$$` case unlinked (issue #1460).
    final generated = name.replaceAll(RegExp(r'^\$+'), '');
    return generated != name && knownTypes.contains(generated);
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
