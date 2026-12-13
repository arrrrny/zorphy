/// Resolution phases: subtree resolution, finalization and the diagnostics
/// that read the resolved graph.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// Phase 3a — resolves [declaration] and its subtree bottom-up into
/// [resolved].
///
/// [inheritedPrincipalKeyFields], [inheritedReplaySafe] and
/// [inheritedDiscriminatorKey] are what the walk carries DOWN; the node's
/// own value wins where it has one. `root` is stamped in a separate
/// top-down pass (Phase 3b) because the root's final node is not built
/// until its children resolve here.
void _resolveSubtree(
  _Declaration declaration,
  List<String>? inheritedPrincipalKeyFields,
  bool? inheritedReplaySafe,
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

  // ZORPHY_E001 (issue #599) — an archetype class declared without the `$`
  // prefix. The `$`-prefixed name is the DECLARATION vehicle: the generator
  // emits `final class Product` from `abstract class $Product`, so a
  // non-prefixed declaration collides with the emitted class and surfaces as
  // a raw analyzer `duplicate_definition` cascade that never names the real
  // cause. Reported here, before emission, for all four archetype decorators
  // (`@ZorphyUnion` lowers to a value and shares this path).
  final declaredName = node.className;
  if (declaredName.isNotEmpty && !declaredName.startsWith(r'$')) {
    final location = HierarchyResolver._nameLocation(declaration.element);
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
            '@Zorphy${HierarchyResolver._archetypeLabel(node.archetype)} but implements '
            '${superType.cleanName}, a '
            '@Zorphy${HierarchyResolver._archetypeLabel(superType.archetype)}',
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
                '${node.cleanName} index "$name" lists a component that is '
                'not a Symbol; a component must be a #field or an ordered '
                '[#a, #b] list of them',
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
        if (_instanceFieldType(declaration.element, component) == null) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" names '
                  '"$component", which the entity does not declare as an '
                  'instance field '
                  '--> fix: add the field or remove it from @ZorphyIndex',
            ),
          );
        }
      }
    }
  }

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
    for (final superElement in HierarchyResolver._transitiveSupertypeElements(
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
      replaySafe: replaySafe,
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
void _finalizeNode(
  ClassElement element,
  ZorphyNodeIr? root,
  Map<ClassElement, ClassElement> parents,
  Map<ClassElement, _Declaration> resolved,
) {
  final declaration = resolved[element];
  if (declaration == null) return;
  final node = declaration.node;

  // Rewrite `superTypes` from the resolved ancestor nodes.
  final resolvedSuperTypes = <ZorphyNodeIr>[
    for (final superElement in HierarchyResolver._transitiveSupertypeElements(
      element,
      parents,
    ))
      if (resolved[superElement] != null) resolved[superElement]!.node,
  ];

  final stamped = node.copyWith(
    superTypes: List.unmodifiable(resolvedSuperTypes),
    root: root,
  );
  resolved[element] = _Declaration(element, stamped);

  // Recurse into children, passing this node as their `root`.
  final finalizedChildren = <ZorphyNodeIr>[];
  for (final child in node.directSubTypes) {
    // Every child node was produced from a declaration in `resolved`, so
    // the lookup cannot miss: the old defensive null branch kept a
    // statement-deletion mutant no reachable fixture could ever kill
    // (specs/440 row 27).
    final childElement = _elementForChild(child, resolved);
    _finalizeNode(childElement, stamped, parents, resolved);
    finalizedChildren.add(resolved[childElement]!.node);
  }

  // Issue #293: a union root's forwarded bodies construct its variants. The
  // set of variants whose SOURCE lacks `fromTrusted` is read off the root's
  // own hierarchy children once they are final — the `implements $Union`
  // edge, which exists whether the variant was declared through a redirecting
  // factory or a body one.
  final variantsWithoutFromTrusted = node.isUnion
      ? ArchetypeParser.unionVariantsWithoutFromTrusted([
          for (final child in node.directSubTypes)
            _elementForChild(child, resolved),
        ])
      : const <String>{};

  // Rebuild once more so `directSubTypes` references the finalized children.
  final finalNode = stamped.copyWith(
    directSubTypes: List.unmodifiable(finalizedChildren),
    allConcreteLeaves: List.unmodifiable(<ZorphyNodeIr>[
      for (final child in finalizedChildren)
        if (child.isConcreteLeaf) child else ...child.allConcreteLeaves,
    ]),
    variantsWithoutFromTrusted: variantsWithoutFromTrusted,
  );
  resolved[element] = _Declaration(element, finalNode);
}

/// The element whose resolved node is [child], found by className.
///
/// Total by construction: every node that reaches a `directSubTypes` list
/// was produced from a declaration of [resolved], so a miss is a resolver
/// bug rather than a runtime shape — the old nullable lookup made its
/// caller's null branch unreachable, and unkillable, for every fixture
/// (specs/440 row 27).
ClassElement _elementForChild(
  ZorphyNodeIr child,
  Map<ClassElement, _Declaration> resolved,
) => resolved.values
    .firstWhere((d) => d.node.className == child.className)
    .element;

/// The reason [key] does not name a usable identity field, or `null`.
///
/// [allowNullable] is set for a COMPOSITE key's components, where an absent
/// component is a legitimate partial identity the generated `validateKey`
/// reports as a `FieldViolation` — the issue's own acceptance criterion
/// (issue #843).
String? _principalKeyProblem(
  ClassElement element,
  String key, {
  bool allowNullable = false,
}) {
  final type = _fieldType(element, key);
  if (type == null) return 'names no field on the class';
  if (!allowNullable && type.nullabilitySuffix != NullabilitySuffix.none) {
    return 'is nullable; a principal key must be non-nullable';
  }
  if (!type.isDartCoreString && !type.isDartCoreInt) {
    return 'must be a String or an int, not ${type.getDisplayString()}';
  }
  return null;
}

/// The declared type of the [key] field/getter on [element], or `null`.
DartType? _fieldType(ClassElement element, String key) {
  final getter = element.getGetter(key);
  if (getter != null) return getter.returnType;
  return element.getField(key)?.type;
}

/// Like [_fieldType], but only an INSTANCE member counts.
///
/// Payload extraction skips static getters, so an index component that
/// resolves only to a `static` member would pass validation and fail during
/// emission with a `StateError`. Treating it as undeclared here reports
/// ZORPHY_E007 with its fix hint instead (issue #996).
DartType? _instanceFieldType(ClassElement element, String key) {
  final getter = element.getGetter(key);
  if (getter != null && !getter.isStatic) return getter.returnType;
  final field = element.getField(key);
  if (field != null && !field.isStatic) return field.type;
  return null;
}

/// The `wireName` declared by `@ZorphyField(wireName: …)` on [element], or
/// `null` (zorphy#1025).
///
/// Read from the annotation's CONSTANT value, so the generator never needs
/// `zorphy_annotation` as a compile-time dependency of the analyzed program
/// beyond the element itself.
String? _wireName(Element? element) {
  if (element == null) return null;
  for (final annotation in zorphyFieldChecker.annotationsOf(element)) {
    final name = ConstantReader(annotation).peek('wireName')?.stringValue;
    if (name != null && name.isNotEmpty) return name;
  }
  return null;
}

/// The `@ZorphyMock` hint [element] carries, or `null` (zorphy#1073).
///
/// `example` is lowered to a plain Dart literal by [_lowerExample]; a hint
/// with neither a preset nor a usable example is no hint at all and is
/// dropped, and an example that is not a literal (an enum value) leaves a
/// usable preset in place instead of aborting resolution (zorphy#1076). The
/// same two declaration forms as [_isDomainBool] are checked by the caller:
/// the getter and the field behind it.
ZorphyMock? _mockHint(Element? element) {
  if (element == null) return null;
  for (final annotation in zorphyMockChecker.annotationsOf(element)) {
    final reader = ConstantReader(annotation);
    final preset = reader.peek('preset')?.stringValue;
    final example = reader.peek('example');
    final lowered = example == null || example.isNull
        ? null
        : _lowerExample(example);
    final exampleValue = lowered == _unlowerable ? null : lowered;
    if (preset == null && exampleValue == null) continue;
    return ZorphyMock(preset: preset, example: exampleValue);
  }
  return null;
}

/// Sentinel for a hint component that is not a Dart literal.
const Object _unlowerable = _Unlowerable();

class _Unlowerable {
  const _Unlowerable();
}

/// [reader]'s value as a plain Dart literal, collection elements included.
///
/// `ConstantReader.literalValue` lowers only the OUTERMOST constant: the
/// elements of a `List` come back as analyzer objects, so the mock emitter's
/// kind check rejects a valid `[7, 8]` example and silently falls back to the
/// type-derived seed (zorphy#1076). Recurse through lists, sets and maps; a
/// scalar keeps its literal.
///
/// An unsupported constant (an enum value, a type literal) is answered with
/// [_unlowerable] instead of throwing: the caller drops the example but keeps
/// a usable preset.
Object? _lowerExample(ConstantReader reader) {
  if (reader.isNull) return null;
  if (reader.isList) return _lowerItems(reader.listValue, asSet: false);
  if (reader.isSet) return _lowerItems(reader.setValue, asSet: true);
  if (reader.isMap) {
    final lowered = <Object?, Object?>{};
    for (final entry in reader.mapValue.entries) {
      final key = entry.key == null
          ? null
          : _lowerExample(ConstantReader(entry.key!));
      final value = entry.value == null
          ? null
          : _lowerExample(ConstantReader(entry.value!));
      if (key == _unlowerable || value == _unlowerable) return _unlowerable;
      lowered[key] = value;
    }
    return lowered;
  }
  if (!reader.isLiteral) return _unlowerable;
  return reader.literalValue;
}

/// [_lowerExample] over one collection's elements.
Object? _lowerItems(Iterable<DartObject> items, {required bool asSet}) {
  final lowered = [
    for (final item in items) _lowerExample(ConstantReader(item)),
  ];
  if (lowered.contains(_unlowerable)) return _unlowerable;
  return asSet ? lowered.toSet() : lowered;
}

/// Whether [element] carries `@ZorphyField(ignore: true)` (zorphy#1025).
///
/// `@JsonKey(ignore: true)` is honored too: the first-party annotation wins
/// when it states a value, matching the `wireName` precedence.
bool _isIgnored(Element? element) {
  if (element == null) return false;
  for (final annotation in zorphyFieldChecker.annotationsOf(element)) {
    final ignore = ConstantReader(annotation).peek('ignore')?.boolValue;
    if (ignore != null) return ignore;
  }
  for (final annotation in jsonKeyChecker.annotationsOf(element)) {
    final ignore = ConstantReader(annotation).peek('ignore')?.boolValue;
    if (ignore != null) return ignore;
  }
  return false;
}

/// The `name` declared by `@JsonKey(name: …)` on [element], or `null`.
///
/// Recognized by analyzer URI only: `zorphy_annotation` does not depend on
/// `package:json_annotation`, and this keeps the annotation working until
/// Layer 0 drops it in 3.9.0 (zorphy#1025, Decision 3).
String? _jsonKeyName(Element? element) {
  if (element == null) return null;
  for (final annotation in jsonKeyChecker.annotationsOf(element)) {
    final name = ConstantReader(annotation).peek('name')?.stringValue;
    if (name != null && name.isNotEmpty) return name;
  }
  return null;
}
