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

/// For each type written in [type] that this build could not resolve, the ONE
/// directly implemented wire interface of the archetype SPEC declaring it
/// (arrrrny/zorphy#1257).
///
/// A generated `<library>.zorphy.dart` part is an output of the build phase
/// that resolves its importers, so build_runner refuses to serve it while they
/// resolve (`isReadableId` rejects a same-phase output) and a root declared
/// there is an [InvalidType] with no element. The root's SPEC (`$Root`) lives
/// in the source library, which DOES resolve, and the generated root carries
/// the spec's interfaces, so the [_wireInterfaceCodecs] rule applied to the
/// spec recovers the delegation without the part. The library's own scope
/// resolves the spec exactly as the source does (imports, exports, `show` /
/// `hide` and shadowing included), and a prefixed reference (`p.Price`) is
/// resolved through that prefix's namespace.
///
/// The recovered codec is keyed by the text the source wrote (`p.Price`),
/// because that is the text the emitters look it up by, and the interface is
/// recorded only under a name the consuming library can actually see: a
/// hidden or shadowed interface would emit a name the generated part cannot
/// compile against, so the native fallback is kept instead.
///
/// Only names the source wrote but no element in [type] answered are
/// considered, so a resolved type keeps its own interfaces. A spec with none
/// or several candidate interfaces records nothing (fail closed).
Map<String, String> _unresolvedWireInterfaceCodecs(
  DartType type,
  Fragment fragment,
  LibraryElement library,
) {
  final unresolved = _unresolvedTypeReferences(type, fragment);
  if (unresolved.isEmpty) return const {};
  final scope = library.firstFragment.scope;
  final codecs = <String, String>{};
  for (final reference in unresolved) {
    final spec = _specFor(reference, scope);
    if (spec is! ClassElement) continue;
    final interface = _singleWireInterface(spec.interfaces);
    if (interface == null) continue;
    final interfaceText = _visibleTypeText(
      interface,
      reference.qualifier,
      scope,
    );
    if (interfaceText != null) {
      codecs[_writtenText(reference)] = interfaceText;
    }
  }
  return Map.unmodifiable(codecs);
}

/// The archetype spec `$<name>` of [reference], resolved through [scope] or,
/// for a prefixed reference, through that prefix's namespace.
ClassElement? _specFor(_UnresolvedReference reference, Scope scope) {
  final namespace = _namespaceOf(reference.qualifier, scope);
  if (namespace == null) return null;
  final spec = namespace.lookup('\$${reference.name}').getter;
  return spec is ClassElement ? spec : null;
}

/// The namespace [qualifier] names in [scope]: [scope] itself when the
/// reference is unprefixed, the import prefix's namespace when it is, and null
/// when the qualifier names no prefix.
Scope? _namespaceOf(String qualifier, Scope scope) {
  if (qualifier.isEmpty) return scope;
  final prefix = scope.lookup(qualifier).getter;
  return prefix is PrefixElement ? prefix.scope : null;
}

/// How [interface] can be written from [scope]: its bare name when the library
/// sees it directly, `<qualifier>.<name>` when the reference's import prefix
/// exposes it, and null when it is hidden or shadowed.
///
/// A `hide`d interface still leaves the root and its spec visible, so recovery
/// would otherwise record a name the generated part cannot compile against.
String? _visibleTypeText(
  InterfaceType interface,
  String qualifier,
  Scope scope,
) {
  final text = _typeText(interface);
  if (text.isEmpty) return null;
  if (_namesDeclaration(scope.lookup(text).getter, interface.element)) {
    return text;
  }
  if (qualifier.isEmpty) return null;
  final namespace = _namespaceOf(qualifier, scope);
  if (namespace != null &&
      _namesDeclaration(namespace.lookup(text).getter, interface.element)) {
    return '$qualifier.$text';
  }
  return null;
}
