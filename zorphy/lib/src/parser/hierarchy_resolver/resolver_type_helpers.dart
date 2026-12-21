/// Type and intent helpers: payload encodability, command remediation and
/// the small type predicates the resolver reads.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

({bool encodable, bool entity}) _intentEncodability(
  DartType type, {
  LibraryElement? currentLibrary,
  Set<String> visited = const {},
}) {
  // The top type — `dynamic`, `Object`, `Object?`, `Null` — is a canonical
  // JSON form wherever it appears (a bare value, a collection element, a map
  // key). Checked by display string so `dynamic` (whose element is null) and
  // an inferred `Map<dynamic, dynamic>` from `const {}` both resolve.
  final selfName = type.getDisplayString().replaceAll(r'$', '');
  if (const {'dynamic', 'Object', 'Object?', 'Null'}.contains(selfName)) {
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
  // on the allowlist. A RAW `List`/`Set`/`Map`/`Iterable` (no type arguments)
  // is accepted and its contents are checked at runtime, exactly as the
  // pre-#600 allowlist did. `Set`/`Iterable` with a declared element are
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
      if (const {'String', 'dynamic', 'Object', 'Object?'}.contains(key)) {
        if (_isCollectionType(args[1])) {
          return (encodable: false, entity: false);
        }
        return _intentEncodability(
          args[1],
          currentLibrary: currentLibrary,
          visited: visited,
        );
      }
      return (encodable: false, entity: false);
    }
    if (args.length != 1) return (encodable: false, entity: false);
    // A nested collection element (`List<List<T>>`, `List<Map<…>>`) has no
    // recursive boundary element codec — reject it (issue #606 review).
    if (_isCollectionType(args[0])) {
      return (encodable: false, entity: false);
    }
    return _intentEncodability(
      args[0],
      currentLibrary: currentLibrary,
      visited: visited,
    );
  }
  // A LOCALLY DECLARED `@ZorphyValue` DTO is a canonical command payload. An
  // IMPORTED value is rejected: the composer's `knownNodes` does not contain
  // it, so the boundary codec would treat it as a scalar, preserve the object
  // on encode and reject the replayed map on decode (issue #606 review).
  if (element is ClassElement) {
    final declaration = ArchetypeParser.parse(element);
    if (declaration != null && declaration.kind == ArchetypeKind.value) {
      final isLocal =
          currentLibrary != null &&
          element.library.identifier == currentLibrary.identifier;
      if (!isLocal) return (encodable: false, entity: false);
      // A LOCAL `@ZorphyValue` is a canonical command payload only when its
      // OWN fields are themselves encodable: the boundary codec classifies the
      // value as a scalar and preserves the instance verbatim, so a nested
      // `Duration`/`Set`/imported value would `toWire()` as a raw object
      // `jsonEncode` cannot serialize and `fromWire` could not reconstruct
      // (issue #606 review). Recurse through the value's fields with a cycle
      // guard so a self-referential value type terminates.
      final key = _qualifiedName(element);
      if (!visited.contains(key)) {
        visited = {...visited, key};
      } else {
        return (encodable: true, entity: false);
      }
      for (final field in element.fields) {
        if (field.isStatic) continue;
        final verdict = _intentEncodability(
          field.type,
          currentLibrary: currentLibrary,
          visited: visited,
        );
        if (!verdict.encodable) return (encodable: false, entity: false);
      }
      return (encodable: true, entity: false);
    }
    if (declaration != null && declaration.kind == ArchetypeKind.entity) {
      return (encodable: false, entity: true);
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

String _cleanName(String? name) => (name ?? '').replaceAll(r'$', '');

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

/// Whether [element] declares the Zorphy wire contract itself: a static
/// `fromWire` returning `ZorphyBoundaryResult<…>`, at no type parameters.
///
/// The shared test of both readers below: [_wireElementTypes] records the
/// type that owns the contract, [_wireInterfaceCodecs] the interface a field
/// type delegates it to.
bool _declaresWireContract(InterfaceElement element) =>
    element.typeParameters.isEmpty &&
    element.methods.any((method) {
      if (!method.isStatic || method.name != 'fromWire') return false;
      final returnType = method.returnType;
      return returnType is InterfaceType &&
          returnType.element.name == 'ZorphyBoundaryResult';
    });

/// Whether [element]'s static `fromWire` can be called from BOTH wire sites.
///
/// The boundary codec forwards the recursion policy as optional named
/// arguments (`mode`, `depth`, `maxDepth`), while the patch envelope calls
/// `fromWire(map)` with the map alone. A MISSING named parameter breaks the
/// first call; a REQUIRED one (named or positional) breaks the second. So the
/// signature must take exactly one required positional argument and declare
/// all three named parameters as optional (arrrrny/zorphy#1238 review).
bool _forwardsRecursionPolicy(InterfaceElement element) {
  for (final method in element.methods) {
    if (!method.isStatic || method.name != 'fromWire') continue;
    final parameters = method.formalParameters;
    if (parameters.where((p) => p.isRequiredPositional).length != 1) {
      return false;
    }
    if (parameters.any((p) => p.isRequiredNamed)) return false;
    for (final name in const ['mode', 'depth', 'maxDepth']) {
      final matches = parameters.where((p) => p.isNamed && p.name == name);
      if (matches.length != 1 || matches.single.isRequired) return false;
    }
    return true;
  }
  return false;
}

/// The names of types appearing in [type] (itself or as a type argument)
/// that declare the Zorphy wire contract — a static `fromWire` returning
/// `ZorphyBoundaryResult<…>`.
///
/// The boundary codec must decode these through their own codec; a reified
/// `is` test can never succeed for a nested wire value (arrrrny/zorphy#1035).
/// Generic types are excluded: a generic leaf's `fromWire` needs per-type-
/// parameter codecs the node paths cannot forward, and `Box<T>.fromWire` is
/// not valid Dart anyway (fail closed, mirroring `_known`). A type with an
/// unrelated `static fromWire` (e.g. `ZorphyFilter<T>`) is not a wire type.
Set<String> _wireElementTypes(DartType type) {
  final names = <String>{};
  void walk(DartType current) {
    final element = current.element;
    if (element is InterfaceElement && _declaresWireContract(element)) {
      final name = _typeText(current);
      if (name.isNotEmpty) names.add(name);
    }
    if (current is InterfaceType) {
      for (final argument in current.typeArguments) {
        walk(argument);
      }
    }
  }

  walk(type);
  return Set.unmodifiable(names);
}

/// For each type in [type] (itself or a type argument) that declares the
/// Zorphy wire contract, the name of the ONE directly implemented interface
/// that declares the same contract, keyed by the type's source name
/// (arrrrny/zorphy#1238).
///
/// A generated GraphQL union root implements `<Union>GraphqlWire`, an
/// adapter interface whose static `fromWire` dispatches on `__typename`; the
/// root's own `fromWire` is the native `kind` codec. Recording the adapter
/// lets the codec decode a field through it while the field keeps the sealed
/// root type (assignable and seedable) instead of the interface.
///
/// An explicit interface contract is preferred over the type's own codec, not
/// used as a fallback: the root declares a qualifying `fromWire` too, so a
/// fallback-only rule would never select the adapter (the design note on
/// #1238). Ambiguity fails closed — with two candidate interfaces the choice
/// would be arbitrary, so only the type's own codec is recorded. A candidate
/// whose `fromWire` cannot serve both call sites ([_forwardsRecursionPolicy])
/// is not recorded either: the emitted code would not compile.
Map<String, String> _wireInterfaceCodecs(DartType type) {
  final codecs = <String, String>{};
  void walk(DartType current) {
    final element = current.element;
    if (element is InterfaceElement && _declaresWireContract(element)) {
      final name = _typeText(current);
      final interface = _singleWireInterface(element.interfaces);
      if (name.isNotEmpty && interface != null) {
        codecs[name] = _typeText(interface);
      }
    }
    if (current is InterfaceType) {
      for (final argument in current.typeArguments) {
        walk(argument);
      }
    }
  }

  walk(type);
  return Map.unmodifiable(codecs);
}

/// The ONE of [interfaces] that declares the Zorphy wire contract and can
/// serve both wire sites, or null when none or several do.
///
/// Ambiguity fails closed: with two candidate interfaces the choice would be
/// arbitrary ([_wireInterfaceCodecs]).
InterfaceType? _singleWireInterface(Iterable<InterfaceType> interfaces) {
  final candidates = <String, InterfaceType>{
    for (final interface in interfaces)
      if (_declaresWireContract(interface.element) &&
          _forwardsRecursionPolicy(interface.element))
        _typeText(interface): interface,
  }..remove('');
  return candidates.length == 1 ? candidates.values.single : null;
}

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
