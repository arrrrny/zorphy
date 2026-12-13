/// Phase 3b and the diagnostics helpers that read the finalized graph.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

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
    for (final superElement in _transitiveSupertypeElements(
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
