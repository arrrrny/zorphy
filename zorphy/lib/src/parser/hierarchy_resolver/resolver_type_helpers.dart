/// Type and intent helpers: payload encodability, command remediation and
/// the small type predicates the resolver reads.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// Identity checker for the wire result type: a same-named type declared in
/// another library is not the Zorphy wire contract.
const _boundaryResultChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/boundary.dart#ZorphyBoundaryResult',
);

/// The family markers a GENERATED value/union class implements. The `$Spec`
/// carries the archetype annotation, but a consumer imports the generated
/// class (`SellerKey`, not `$SellerKey`), so the marker is what identifies it
/// across a library boundary (arrrrny/zorphy#1272).
const _valueBaseChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/archetype_bases.dart#ZorphyValueBase',
);
const _unionBaseChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/archetype_bases.dart#ZorphyUnionBase',
);

bool _implementsArchetypeBase(ClassElement element, TypeChecker checker) =>
    element.allSupertypes.any(checker.isExactlyType);

({bool encodable, bool entity}) _intentEncodability(
  DartType type, {
  Set<String> visited = const {},
}) {
  // The top type — `Object`, `Object?`, `Null` — is a canonical JSON form
  // wherever it appears (a bare value, a collection element, a map key).
  // Checked by display string so an inferred `Map<Object, Object>` from
  // `const {}` resolves.
  //
  // `dynamic` is deliberately NOT canonical (#1024): it admits any value,
  // including instances with no JSON form, so it can never be hashed
  // deterministically. `canonical_json.dart`'s `hasCanonicalJsonForm` rejects
  // it and this verdict must agree, or Layer 0 validation and the generator
  // disagree about the same field (arrrrny/zorphy#1272).
  final selfName = type.getDisplayString().replaceAll(r'$', '');
  if (selfName == 'dynamic') return (encodable: false, entity: false);
  if (const {'Object', 'Object?', 'Null'}.contains(selfName)) {
    return (encodable: true, entity: false);
  }
  final element = type.element;
  if (element == null) return (encodable: false, entity: false);
  if (element is EnumElement) return (encodable: true, entity: false);
  final display = element.name ?? '';
  if (const {'String', 'int', 'double', 'num', 'bool'}.contains(display)) {
    return (encodable: true, entity: false);
  }
  // `DateTime` is the only temporal type with a boundary wire codec (an
  // ISO-8601 String). `Duration`/`Uri` are deliberately NOT on the allowlist:
  // the boundary `_Shape` classifier has no wire form for them, so an
  // accepted value would `toWire()` as a raw instance `jsonEncode` cannot
  // serialize and `fromWire` could not reconstruct (issue #606 review).
  if (display == 'DateTime') return (encodable: true, entity: false);
  // `ZorphyPatch<T>` over a STANDALONE `@ZorphyEntity` `T`: a partial
  // aggregate mutation whose patch implements `ZorphyPatch<T>` directly, so
  // the boundary decoder's `<T>Patch.fromWire` is assignable to the declared
  // type. A generic entity root (`$Box<T>`) is rejected — patch generation
  // skips generic roots, so the decoder name would be invalid — and a
  // hierarchy LEAF is rejected: its patch extends the ROOT's patch and
  // implements only `ZorphyPatch<Root>`, which is not assignable to the
  // declared `ZorphyPatch<Leaf>` (issue #606 review).
  if (display == 'ZorphyPatch' && type is InterfaceType) {
    final args = type.typeArguments;
    if (args.length == 1 && _isStandaloneEntity(args.first)) {
      return (encodable: true, entity: false);
    }
    return (encodable: false, entity: false);
  }
  // Collections: a `List<T>`/`Map<String, V>` whose element/value is itself
  // on the allowlist. A RAW `List`/`Set`/`Map`/`Iterable` is NOT: its implicit
  // arguments are `dynamic`, which `canonical_json.dart` rejects (#1024), so
  // `Map get raw` is the same non-canonical payload as `Map<dynamic, dynamic>`
  // (arrrrny/zorphy#1272). `Set`/`Iterable` with a declared element are
  // rejected: the boundary codec has no Set/Iterable wire shape and
  // `ZorphyIntentDigest` rejects a Set (iteration-order leak), so an accepted
  // Set would pass generation then throw at `intentDigest()` (issue #606
  // review). Nested collections (`List<List<T>>`) are rejected: the boundary
  // `_encodeElement`/`_elementDecode` do not recurse element codecs through
  // an inner collection, so a JSON replay could not reconstruct the inner
  // values (issue #606 review).
  if (type is InterfaceType &&
      const {'List', 'Set', 'Map', 'Iterable'}.contains(display)) {
    final args = type.typeArguments;
    if (args.isEmpty) return (encodable: true, entity: false);
    if (display != 'Map' && display != 'List') {
      return (encodable: false, entity: false);
    }
    // `Map<K, V>`: the key must be a String (or the top type, which
    // `jsonEncode` coerces to a string key); the value recurses.
    // `List<T>`: the single element recurses.
    if (display == 'Map') {
      if (args.length != 2) return (encodable: false, entity: false);
      final key = args[0].getDisplayString().replaceAll(r'$', '');
      if (const {'String', 'Object', 'Object?'}.contains(key)) {
        if (_isCollectionType(args[1])) {
          return (encodable: false, entity: false);
        }
        return _intentEncodability(args[1], visited: visited);
      }
      return (encodable: false, entity: false);
    }
    if (args.length != 1) return (encodable: false, entity: false);
    // A nested collection element (`List<List<T>>`, `List<Map<…>>`) has no
    // recursive boundary element codec — reject it (issue #606 review).
    if (_isCollectionType(args[0])) {
      return (encodable: false, entity: false);
    }
    return _intentEncodability(args[0], visited: visited);
  }
  // A `@ZorphyValue`/`@ZorphyUnion` DTO is a canonical command payload,
  // whichever library declares it (arrrrny/zorphy#1272): the field is emitted
  // through the value's own generated `toWire()`/`fromWire(...)` (the
  // boundary codec classifies it as a nested wire type), so a local and an
  // imported declaration are the same contract. The declaration is read from
  // the `$Spec` when the source names it; a consumer importing the GENERATED
  // class is recognized by the family marker the part implements.
  if (element is ClassElement) {
    final declaration = ArchetypeParser.parse(element);
    if (declaration != null && declaration.kind == ArchetypeKind.entity) {
      return (encodable: false, entity: true);
    }
    final isDeclaredValue =
        declaration != null && declaration.kind == ArchetypeKind.value;
    final isGeneratedValue =
        declaration == null &&
        _implementsArchetypeBase(element, _valueBaseChecker);
    final isGeneratedUnion =
        declaration == null &&
        _implementsArchetypeBase(element, _unionBaseChecker);
    if (isDeclaredValue || isGeneratedValue || isGeneratedUnion) {
      // The payload is canonical only when the value's OWN fields are: the
      // boundary codec preserves a value it does not classify as a scalar, so
      // a nested `Duration`/`Set`/unencodable value would `toWire()` as a raw
      // object `jsonEncode` cannot serialize and `fromWire` could not
      // reconstruct (issue #606 review). Recurse with a cycle guard so a
      // self-referential value type terminates.
      //
      // The SPEC carries the author's payload declarations; a GENERATED class
      // adds non-payload members (`copyWith`, `toString`, …) to the same
      // surface, so a generated type is resolved back to its `$Spec` first.
      // A generated class with no readable spec is trusted: its own codec was
      // generated (and validated) by zorphy in the library that declares it.
      final spec = declaration != null ? element : _specOf(element);
      final key = _qualifiedName(spec ?? element);
      if (visited.contains(key)) return (encodable: true, entity: false);
      final next = {...visited, key};
      final specDeclaration = spec == null ? null : ArchetypeParser.parse(spec);
      // A union's payload IS its variants' payloads: the root's dispatch
      // encodes whichever variant it holds, so every variant is checked.
      final targets = <ClassElement>[
        ?spec,
        if ((specDeclaration?.isUnion ?? false) || isGeneratedUnion)
          ...ArchetypeParser.unionVariants(spec ?? element),
      ];
      for (final target in targets) {
        for (final getter in target.getters) {
          if (getter.isStatic) continue;
          if (_isComputedGetter(getter, target)) continue;
          final verdict = _intentEncodability(getter.returnType, visited: next);
          if (!verdict.encodable) return (encodable: false, entity: false);
        }
      }
      return (encodable: true, entity: false);
    }
  }
  // Anything else is an unknown class with no canonical command form.
  return (encodable: false, entity: false);
}

/// Whether [type] is a `List`/`Set`/`Map`/`Iterable` (a nested collection
/// element the boundary codec cannot recurse element codecs through).
bool _isCollectionType(DartType type) {
  final element = type.element;
  return element != null &&
      const {'List', 'Set', 'Map', 'Iterable'}.contains(element.name);
}

/// Whether [type] is a `@ZorphyEntity` that is NOT a hierarchy leaf and NOT
/// generic — the only entity shape whose `<T>Patch` implements
/// `ZorphyPatch<T>` directly (issue #606 review).
bool _isStandaloneEntity(DartType type) {
  final element = type.element;
  if (element is! ClassElement) return false;
  final declaration = ArchetypeParser.parse(element);
  if (declaration == null || declaration.kind != ArchetypeKind.entity) {
    return false;
  }
  if (type is InterfaceType && type.typeArguments.isNotEmpty) return false;
  return !_isHierarchyLeaf(element);
}

/// Whether [element] extends another `@ZorphyEntity` (a hierarchy leaf).
bool _isHierarchyLeaf(ClassElement element) {
  for (final supertype in element.allSupertypes) {
    final superElement = supertype.element;
    if (superElement is ClassElement && superElement != element) {
      final declaration = ArchetypeParser.parse(superElement);
      if (declaration != null && declaration.kind == ArchetypeKind.entity) {
        return true;
      }
    }
  }
  return false;
}

String _qualifiedName(ClassElement element) {
  final name = element.name ?? '';
  final uri = element.library.uri.toString();
  return '$uri#$name';
}

/// The `$Spec` of a GENERATED [element] in the same library, or null when the
/// library declares none under the conventional `$<Name>` name.
///
/// A generated part is `part of` the spec's library, so the declaration the
/// author wrote is one `library.classes` walk away (arrrrny/zorphy#1272).
ClassElement? _specOf(ClassElement element) {
  final name = element.name;
  if (name == null || name.isEmpty) return null;
  for (final candidate in element.library.classes) {
    if (candidate.name != '\$$name') continue;
    if (ArchetypeParser.parse(candidate) != null) return candidate;
  }
  return null;
}

String _cleanName(String? name) => (name ?? '').replaceAll(r'$', '');

/// One type reference the source wrote: the import [qualifier] it was written
/// under (`''` when unprefixed) and the bare type [name].
typedef _UnresolvedReference = ({String qualifier, String name});

/// [reference] exactly as the source wrote it (`Price` or `p.Price`) — the key
/// the emitters look a recovered codec up by.
String _writtenText(_UnresolvedReference reference) =>
    reference.qualifier.isEmpty
    ? reference.name
    : '${reference.qualifier}.${reference.name}';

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

/// Whether [found] is the declaration [target] names. The analyzer's namespace
/// views are not guaranteed to hand back the identical element instance, so a
/// match is also accepted on the library-qualified name.
bool _namesDeclaration(Element? found, InterfaceElement target) {
  if (found == null) return false;
  if (found == target) return true;
  final name = target.name;
  return name != null &&
      found.name == name &&
      found.library?.uri == target.library.uri;
}

/// The type references [type]'s source text writes that its resolved elements
/// do NOT name: the [InvalidType] leaves recovered from source
/// ([declaredTypeText]), net of every name the type tree did resolve, each with
/// the import qualifier it was written under (`p` in `p.Price`).
Set<_UnresolvedReference> _unresolvedTypeReferences(
  DartType type,
  Fragment fragment,
) {
  final resolved = <String>{};
  void collect(DartType current) {
    final name = current.element?.name;
    if (name != null) resolved.add(name);
    if (current is InterfaceType) {
      for (final argument in current.typeArguments) {
        collect(argument);
      }
    }
  }

  collect(type);
  final text = declaredTypeText(type, fragment);
  final matches = _typeIdentifier.allMatches(text).toList(growable: false);
  final references = <_UnresolvedReference>{};
  for (var i = 0; i < matches.length; i++) {
    final match = matches[i];
    final name = match.group(0)!;
    // A dotted name's head is a qualifier, not a type: `p` in `p.Price`.
    if (i + 1 < matches.length &&
        matches[i + 1].start == match.end + 1 &&
        text[match.end] == '.') {
      continue;
    }
    if (resolved.contains(name)) continue;
    final qualifier =
        i > 0 &&
            matches[i - 1].end == match.start - 1 &&
            text[match.start - 1] == '.'
        ? matches[i - 1].group(0)!
        : '';
    references.add((qualifier: qualifier, name: name));
  }
  return references;
}

final _typeIdentifier = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');
