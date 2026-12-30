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
    for (final superElement in _transitiveSupertypeElements(element, parents))
      if (resolved[superElement] != null) resolved[superElement]!.node,
  ];

  final stamped = node.copyWith(
    superTypes: List.unmodifiable(resolvedSuperTypes),
    root: root,
  );
  resolved[element] = _Declaration(element, stamped, declaration.declaration);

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
  resolved[element] = _Declaration(element, finalNode, declaration.declaration);
}

/// The element whose resolved node is [child], found by `qualifiedName`.
///
/// The IR is keyed by `qualifiedName` (`libraryUri#ClassName`), which is the
/// only identity unique across libraries: two nodes can share a `className`
/// (arrrrny/zorphy#1447), and matching on the bare name would resolve [child]
/// to the WRONG declaration and finalize the hierarchy against it. The
/// `className` fallback applies only to a hand-built IR whose nodes carry an
/// empty `qualifiedName` (the resolver always fills it).
ClassElement _elementForChild(
  ZorphyNodeIr child,
  Map<ClassElement, _Declaration> resolved,
) {
  final byQualified = child.qualifiedName.isEmpty ? null : child.qualifiedName;
  if (byQualified != null) {
    return resolved.values
        .firstWhere((d) => d.node.qualifiedName == byQualified)
        .element;
  }
  // Hand-built IR with an empty `qualifiedName`: fall back to the bare name.
  return resolved.values
      .firstWhere((d) => d.node.className == child.className)
      .element;
}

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

/// The declared type of the [key] field/getter on [element] or its
/// supertypes, or `null`. issue #1450: the walk must cover `allSupertypes`, so
/// an inherited field/principal key resolves instead of reporting "no such
/// field" on the concrete element.
DartType? _fieldType(ClassElement element, String key) {
  final own = _declaredMemberType(element, key);
  if (own != null) return own;
  for (final supertype in element.allSupertypes) {
    final t = _declaredMemberType(supertype.element as ClassElement, key);
    if (t != null) return t;
  }
  return null;
}

DartType? _declaredMemberType(ClassElement element, String key) {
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
  final own = _instanceMemberType(element, key);
  if (own != null) return own;
  // issue #1450: walk `allSupertypes` so an inherited field resolves.
  for (final supertype in element.allSupertypes) {
    final t = _instanceMemberType(supertype.element as ClassElement, key);
    if (t != null) return t;
  }
  return null;
}

DartType? _instanceMemberType(ClassElement element, String key) {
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
/// `example` is lowered from its constant representation to a Dart literal,
/// recursively for collections (zorphy#1076): source_gen returns a
/// collection's elements, keys and values as constant objects, which the
/// emitter could never match against a declared type. An example that is not
/// a literal at all (an enum constant, a symbol) is dropped instead of
/// failing resolution: a hint with a usable preset keeps it, and otherwise
/// normal type-derived seeding continues. The same two declaration forms as
/// [_isDomainBool] are checked by the caller: the getter and the field behind
/// it.
ZorphyMock? _mockHint(Element? element) {
  if (element == null) return null;
  for (final annotation in zorphyMockChecker.annotationsOf(element)) {
    final reader = ConstantReader(annotation);
    final preset = reader.peek('preset')?.stringValue;
    final example = reader.peek('example');
    Object? exampleValue;
    if (example != null && !example.isNull) {
      try {
        exampleValue = _lowerConstant(example);
      } on FormatException {
        // Not a literal (e.g. `Tier.free`): the preset, if any, still applies.
        exampleValue = null;
      }
    }
    if (preset == null && exampleValue == null) continue;
    return ZorphyMock(preset: preset, example: exampleValue);
  }
  return null;
}

/// Lowers [reader]'s constant to the Dart literal it represents, recursing
/// into collection elements, keys and values (zorphy#1076).
///
/// Throws [FormatException] when any part is not a literal. The caller drops
/// the whole example then: a partially lowered collection with holes would
/// silently seed `null`s.
Object? _lowerConstant(ConstantReader reader) {
  if (reader.isNull) return null;
  if (reader.isBool) return reader.boolValue;
  if (reader.isString) return reader.stringValue;
  if (reader.isInt) return reader.intValue;
  if (reader.isDouble) {
    final value = reader.doubleValue;
    // `double.nan` / `double.infinity` are constants, not literals: the
    // emitter renders them as the undefined identifiers `NaN` / `Infinity`.
    if (!value.isFinite) {
      throw FormatException('Not a finite double literal.', value);
    }
    return value;
  }
  if (reader.isList) {
    return [
      for (final item in reader.listValue) _lowerConstant(ConstantReader(item)),
    ];
  }
  if (reader.isSet) {
    return {
      for (final item in reader.setValue) _lowerConstant(ConstantReader(item)),
    };
  }
  if (reader.isMap) {
    return {
      for (final entry in reader.mapValue.entries)
        _lowerConstant(ConstantReader(entry.key)): _lowerConstant(
          ConstantReader(entry.value),
        ),
    };
  }
  throw FormatException('Not a literal constant.', reader.objectValue);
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

/// Whether [element]'s field participates in an intent digest
/// (`@ZorphyField(includeInDigest: false)` excludes it, zorphy#1273).
///
/// Defaults to `true`: only the first-party annotation can exclude a field,
/// and `@JsonKey` has no equivalent option.
bool _includeInDigest(Element? element) {
  if (element == null) return true;
  for (final annotation in zorphyFieldChecker.annotationsOf(element)) {
    final include = ConstantReader(annotation)
        .peek('includeInDigest')
        ?.boolValue;
    if (include != null) return include;
  }
  return true;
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

/// ZORPHY_E009/E010 — the intent's DIGEST configuration must be honest
/// (zorphy#1273).
///
/// `intentDigest()` is the durable identity a replay is keyed on, while the
/// wire payload is the crash-recovery checkpoint. A field may leave the digest
/// (that is the feature), but it must never leave it by ACCIDENT:
///
///  * an `identity` entry naming no assembled payload field would silently
///    hash less than the author believes (E009);
///  * an `identity` entry naming an ignored field, or one the field annotation
///    already excludes, is a contradiction between the two declarations
///    (E009);
///  * a `@ZorphyRedacted()` secret still hashed into the digest defeats the
///    annotation's purpose at the persisted boundary (E010).
void _checkIntentDigestIdentity(
  ZorphyNodeIr root,
  List<ZorphyDiagnostic> diagnostics,
) {
  void walk(ZorphyNodeIr node) {
    if (node.archetype == ArchetypeKind.intent) {
      final seen = <String>{};
      // The SAME assembly the emitter's `_payloadFields` performs: a name hidden
      // by a computed getter (#972) contributes nothing to `intentDigest()`, so
      // an identity entry naming it must not pass validation either.
      final payload = <ZorphyFieldIr>[
        for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
          for (final field in owner.fields)
            if (!node.isComputedMember(field.name))
              if (seen.add(field.name)) field,
      ];
      final byName = {for (final field in payload) field.name: field};
      for (final name in node.identityFields) {
        final field = byName[name];
        final String problem;
        if (field == null) {
          problem =
              'names "$name", which is not a payload field of '
              '${node.cleanName}';
        } else if (field.isIgnored) {
          problem =
              'names "$name", which is ignored by '
              '@ZorphyField(ignore: true) and can never enter intentDigest()';
        } else if (!field.includeInDigest) {
          problem =
              'names "$name", which @ZorphyField(includeInDigest: false) '
              'already excludes from intentDigest()';
        } else {
          continue;
        }
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e009InvalidIntentIdentity,
            nodeName: node.className,
            message:
                '${node.cleanName} @ZorphyIntent(identity:) $problem '
                '--> fix: name a visible, digest-included field or remove it '
                'from identity',
          ),
        );
      }
      // The ASSEMBLED payload, not only this node's own declarations: the
      // digest hashes inherited fields too, and a descendant may redeclare
      // `identity` to re-include a redacted ancestor field (inheritance is
      // whole-list, so the base's exclusion does not protect the leaf).
      for (final field in payload) {
        if (!field.isRedacted || !node.digests(field)) continue;
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e010RedactedInDigest,
            nodeName: node.className,
            message:
                '${node.cleanName} field "${field.name}" is '
                '@ZorphyRedacted() but still hashed into intentDigest(); a '
                'secret must not enter the persisted identity digest '
                '--> fix: @ZorphyField(includeInDigest: false), or exclude it '
                'via @ZorphyIntent(identity: […])',
          ),
        );
      }
    }
    for (final child in node.directSubTypes) {
      walk(child);
    }
  }

  walk(root);
}
