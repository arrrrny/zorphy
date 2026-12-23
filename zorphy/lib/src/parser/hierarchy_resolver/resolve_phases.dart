/// Resolution phases: subtree resolution, finalization and the diagnostics
/// that read the resolved graph.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// Phase 3a — resolves [declaration] and its subtree bottom-up into
/// [resolved].
///
/// [inheritedPrincipalKeyFields], [inheritedReplaySafe],
/// [inheritedIdentityFields] and [inheritedDiscriminatorKey] are what the walk
/// carries DOWN; the node's own value wins where it has one. `root` is
/// stamped in a separate top-down pass (Phase 3b) because the root's final
/// node is not built until its children resolve here.
void _resolveSubtree(
  _Declaration declaration,
  List<String>? inheritedPrincipalKeyFields,
  bool? inheritedReplaySafe,
  List<String>? inheritedIdentityFields,
  String? inheritedDiscriminatorKey,
  Map<ClassElement, ClassElement> parents,
  Map<ClassElement, List<_Declaration>> wiredChildren,
  Map<ClassElement, ClassElement> unionVariants,
  List<ZorphyDiagnostic> diagnostics,
  Map<ClassElement, _Declaration> resolved,
) {
  final node = declaration.node;
  // The wire key belongs to the DISPATCH, so the root owns it and every
  // node below dispatches on the same field. A subtype's own
  // `discriminator:` cannot change it — a hierarchy with two keys could
  // never round-trip.
  final discriminatorKey = inheritedDiscriminatorKey ?? node.discriminatorKey;
  // Identity is inherited whole: a composite root hands its ORDERED
  // component list to every subtype, and a node outside an entity hierarchy
  // has none at all (issue #843).
  final principalKeyFields = node.archetype == ArchetypeKind.entity
      ? (node.principalKeyFields.isNotEmpty
            ? node.principalKeyFields
            : (inheritedPrincipalKeyFields ?? const <String>[]))
      : const <String>[];
  final replaySafe = node.archetype == ArchetypeKind.intent
      ? (node.replaySafe ?? inheritedReplaySafe)
      : null;
  // The durable identity is inherited whole, like the entity's principal key:
  // a field subset declared on the root scopes every leaf's digest (zorphy#1273).
  final identityFields = node.archetype == ArchetypeKind.intent
      ? (node.identityFields.isNotEmpty
            ? node.identityFields
            : (inheritedIdentityFields ?? const <String>[]))
      : const <String>[];

  // ZORPHY_E001 (issue #599) — an archetype class declared without the `$`
  // prefix. The `$`-prefixed name is the DECLARATION vehicle: the generator
  // emits `final class Product` from `abstract class $Product`, so a
  // non-prefixed declaration collides with the emitted class and surfaces as
  // a raw analyzer `duplicate_definition` cascade that never names the real
  // cause. Reported here, before emission, for all four archetype decorators
  // (`@ZorphyUnion` lowers to a value and shares this path).
  final declaredName = node.className;
  if (declaredName.isNotEmpty && !declaredName.startsWith(r'$')) {
    final location = _nameLocation(declaration.element);
    diagnostics.add(
      ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
        nodeName: declaredName,
        message:
            'Invalid archetype declaration "$declaredName"'
            '${location == null ? '' : ' at ${location.path}'}. '
            '--> fix: declare the archetype as '
            '`abstract class \$$declaredName` so zorphy can emit '
            '`final class $declaredName`',
        line: location?.line,
        column: location?.column,
      ),
    );
  }

  // ZORPHY_E002 — a subtype whose archetype differs from a declared parent.
  for (final superType in node.superTypes) {
    if (superType.archetype == node.archetype) continue;
    diagnostics.add(
      ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e002MixedArchetypes,
        nodeName: node.className,
        message:
            '${node.cleanName} is a '
            '@Zorphy${_archetypeLabel(node.archetype)} but implements '
            '${superType.cleanName}, a '
            '@Zorphy${_archetypeLabel(superType.archetype)}',
      ),
    );
    break;
  }

  // ZORPHY_E001 — the identity field must exist, be non-nullable, and be a
  // String or an int.
  if (node.archetype == ArchetypeKind.entity && node.superTypes.isEmpty) {
    final keyFields = principalKeyFields;
    if (keyFields.isEmpty) {
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
          nodeName: node.className,
          message:
              '${node.cleanName} is an @ZorphyEntity root with no '
              'principalKey; declare one (e.g. principalKey: #id, or a '
              'composite principalKey: [#sellerId, #sku])',
        ),
      );
    } else {
      // A repeated component is a declaration mistake, not a longer
      // identity: `principalKeyFields` would list it twice while `encodeKey`
      // dedupes it into one map entry and `keyDigest` folds it twice, so the
      // descriptor would disagree with itself (issue #843 review).
      final seen = <String>{};
      for (final key in keyFields) {
        if (!seen.add(key)) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
              nodeName: node.className,
              message:
                  '${node.cleanName} principalKey lists "$key" more than '
                  'once; declare each component once '
                  '(e.g. principalKey: [#sellerId, #sku])',
            ),
          );
        }
      }
      // A COMPOSITE component may be nullable: the generated
      // `validateKey` is the explicit guard for a partially known identity
      // (issue #843). A scalar identity keeps the v2 rule — one non-nullable
      // field — because there is no second component to fall back on.
      final composite = keyFields.length > 1;
      for (final key in keyFields) {
        final problem = _principalKeyProblem(
          declaration.element,
          key,
          allowNullable: composite,
        );
        if (problem != null) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
              nodeName: node.className,
              message: '${node.cleanName} principalKey "$key" $problem',
            ),
          );
        }
      }
    }
  }

  // ZORPHY_E007 (issue #996) — an index component must name a declared
  // instance field, and one index may not list a component twice (the tuple
  // would be ambiguous while `fields` listed it twice).
  if (node.archetype == ArchetypeKind.entity) {
    for (final index in node.indexes) {
      final name = index.effectiveName.isEmpty ? 'index' : index.effectiveName;
      // The descriptor and `<Entity>Indexes` registry are emitted for the
      // entity ROOT only, so a subtype declaration would be honored by mock
      // seeding yet never reach a descriptor. Reject it at the declaration
      // instead of dropping it silently.
      if (node.superTypes.isNotEmpty) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e007InvalidIndex,
            nodeName: node.className,
            message:
                '${node.cleanName} index "$name" is declared on a subtype; '
                '@ZorphyIndex is only supported on the entity root '
                '--> fix: move the index to the root entity',
          ),
        );
        continue;
      }
      if (index.malformed) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e007InvalidIndex,
            nodeName: node.className,
            message:
                '${node.cleanName} index "$name" lists a malformed component; '
                'a component must be a #field, an ordered [#a, #b] list, '
                'or a dot-separated nested @ZorphyValue getter path',
          ),
        );
      }
      if (index.fields.isEmpty) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e007InvalidIndex,
            nodeName: node.className,
            message:
                '${node.cleanName} index "$name" declares no components '
                '--> fix: name at least one #field in @ZorphyIndex',
          ),
        );
        continue;
      }
      final seen = <String>{};
      for (final component in index.fields) {
        if (!seen.add(component)) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" lists '
                  '"$component" more than once; declare each component once',
            ),
          );
          continue;
        }
        final problem = component.contains('.')
            ? _resolveNestedIndexPath(declaration.element, component).problem
            : (_instanceFieldType(declaration.element, component) == null
                  ? 'is not a declared instance field'
                  : null);
        if (problem != null) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" names '
                  '"$component", which $problem '
                  '--> fix: add the field/getter or remove it from the index',
            ),
          );
        }
      }
    }
  }

  // Attach the RESOLVED segments of every dotted path component (issue
  // #1275): the emitter reads each hop's type and nullability from here, so a
  // nullable intermediate becomes a `?.` hop and the write bridge casts the
  // leaf to its real type. The analyzer walk above validated the same paths;
  // a component with an E007 gets no metadata and blocks generation anyway.
  final resolvedIndexes = <ZorphyIndexIr>[
    for (final index in node.indexes)
      index.copyWith(
        pathSegments: {
          for (final component in index.fields)
            if (component.contains('.'))
              if (_resolveNestedIndexPath(declaration.element, component)
                  case (:final problem, :final segments) when problem == null)
                component: segments,
        },
      ),
  ];

  // Resolve each child first (bottom-up), from its wired declaration — the
  // element is already in hand, so a subtype in another library is found
  // without a name scan (finding: cross-library children never resolved).
  final resolvedChildren = <ZorphyNodeIr>[];
  for (final child
      in wiredChildren[declaration.element] ?? const <_Declaration>[]) {
    _resolveSubtree(
      child,
      principalKeyFields,
      replaySafe,
      identityFields,
      discriminatorKey,
      parents,
      wiredChildren,
      unionVariants,
      diagnostics,
      resolved,
    );
    resolvedChildren.add(resolved[child.element]!.node);
  }

  // `superTypes` is rewritten from the RESOLVED ancestor map, so a caller
  // reading `node.superTypes.first.allConcreteLeaves` sees the real leaf
  // list rather than a stub (finding: superTypes carried pre-wiring stubs).
  final resolvedSuperTypes = <ZorphyNodeIr>[
    for (final superElement in _transitiveSupertypeElements(
      declaration.element,
      parents,
    ))
      if (resolved[superElement] != null) resolved[superElement]!.node,
  ];

  final leaves = <ZorphyNodeIr>[
    for (final child in resolvedChildren)
      if (child.isConcreteLeaf) child else ...child.allConcreteLeaves,
  ];

  resolved[declaration.element] = _Declaration(
    declaration.element,
    node.copyWith(
      discriminatorKey: discriminatorKey,
      principalKeyFields: principalKeyFields,
      indexes: resolvedIndexes,
      replaySafe: replaySafe,
      identityFields: identityFields,
      superTypes: List.unmodifiable(resolvedSuperTypes),
      directSubTypes: List.unmodifiable(resolvedChildren),
      allConcreteLeaves: List.unmodifiable(leaves),
      // `isSyntheticLeaf` is decided by membership in the union variant set,
      // so declaration order cannot flip it (finding: order-dependent flag).
      isSyntheticLeaf: unionVariants.containsKey(declaration.element),
      // A union VARIANT belongs to the union hierarchy even when it carries
      // no `@ZorphyUnion` of its own, so the lint can treat every member of
      // the hierarchy as in scope.
      isUnion: node.isUnion || unionVariants.containsKey(declaration.element),
    ),
  );
}

/// Phase 3b — walks [element]'s subtree top-down, finalizing each node:
///  - rewrites `superTypes` from the fully-resolved ancestor nodes (now
///    available because 3a resolved the whole tree), and
///  - stamps `root` (the root's own node, or `null` on the root itself).
///
/// After recursing into children, the node is rebuilt once more so its
/// `directSubTypes` reference the FINALIZED child nodes (each child's
/// `superTypes` now points at this node's first-pass version — the
/// immutable `copyWith` cannot make both sides `identical` at once, and
/// the second rebuild is the authoritative one for the parent's edges).

/// The `path`, 1-based line and 1-based column of [element]'s declared
/// name, or `null` when the analyzer cannot supply a parsed unit for its
/// library (issue #599).
({String path, int line, int column})? _nameLocation(ClassElement element) {
  final offset = element.firstFragment.nameOffset;
  if (offset == null) return null;
  final session = element.session;
  if (session == null) return null;
  final SomeParsedLibraryResult parsed;
  try {
    parsed = session.getParsedLibraryByElement(element.library);
  } on AnalysisException {
    return null;
  }
  if (parsed is! ParsedLibraryResult) return null;
  for (final unit in parsed.units) {
    if (unit.path != element.firstFragment.libraryFragment.source.fullName) {
      continue;
    }
    final location = unit.lineInfo.getLocation(offset);
    return (
      path: unit.path,
      line: location.lineNumber,
      column: location.columnNumber,
    );
  }
  return null;
}

String _archetypeLabel(ArchetypeKind kind) => switch (kind) {
  ArchetypeKind.entity => 'Entity',
  ArchetypeKind.state => 'State',
  ArchetypeKind.intent => 'Intent',
  ArchetypeKind.value => 'Value',
};

/// The dot-separated nested getter path [component] on [element], walked hop
/// by hop: the reason it cannot be indexed (or `null` when every segment
/// resolves) AND the resolved segment types the emitter consumes.
///
/// Every intermediate container must be a `@ZorphyValue` class (issue #1275):
/// that is the contract whose abstract getters describe nested wire fields,
/// so a path into an arbitrary Dart class cannot be assumed to have a stable
/// wire pointer.
({String? problem, List<ZorphyIndexPathSegment> segments})
_resolveNestedIndexPath(ClassElement element, String component) {
  final names = component.split('.');
  if (names.any((segment) => segment.isEmpty)) {
    return (problem: 'has an empty path segment', segments: const []);
  }
  var owner = element;
  DartType? type;
  final segments = <ZorphyIndexPathSegment>[];
  for (var i = 0; i < names.length; i++) {
    if (i > 0) {
      final container = type?.element;
      if (container is! ClassElement ||
          !ZorphyArchetype.value.checker.hasAnnotationOfExact(container)) {
        return (
          problem:
              'passes through "${names.sublist(0, i).join('.')}", which is '
              'not a @ZorphyValue type',
          segments: List.unmodifiable(segments),
        );
      }
      owner = container;
    }
    type = _instanceFieldType(owner, names[i]);
    if (type == null) {
      return (
        problem: 'has no instance getter "${names[i]}" on ${owner.name}',
        segments: List.unmodifiable(segments),
      );
    }
    segments.add(
      ZorphyIndexPathSegment(
        name: names[i],
        type: type.getDisplayString(),
        isNullable: type.nullabilitySuffix == NullabilitySuffix.question,
      ),
    );
  }
  return (problem: null, segments: List.unmodifiable(segments));
}
