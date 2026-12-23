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

({bool encodable, bool entity}) _intentEncodability(
  DartType type, {
  LibraryElement? currentLibrary,
  Set<String> visited = const {},
  String? written,
}) {
  // The top type `Object`/`Object?`/`Null` is a canonical JSON form wherever
  // it appears (a bare value, a collection element, a map key). Checked by
  // display string so an inferred `Map<Object, Object>` from `const {}`
  // resolves. `dynamic` is deliberately NOT accepted (#1024, #1272): it admits
  // any value, including instances with no JSON form, so it has no canonical
  // form anywhere — the same verdict `canonical_json.dart` reaches, so Layer 0
  // validation and this resolver cannot disagree.
  //
  // [written] is the source text when the caller has the field's fragment:
  // an unresolved type's display string is just `InvalidType`, so the written
  // name is the only way to recover its spec (#1272).
  final sourceText = written ?? type.getDisplayString();
  final selfName = sourceText.replaceAll(r'$', '');
  if (const {'Object', 'Object?', 'Null'}.contains(selfName)) {
    return (encodable: true, entity: false);
  }
  final element = type.element;
  if (element == null) {
    // A generated class declared in a sibling library's same-phase part is
    // unreadable here (arrrrny/zorphy#1257), so the written name has no
    // element even though its SPEC resolves. Recover the spec and judge it:
    // a `@ZorphyValue`/`@ZorphyUnion` payload is canonical, a raw entity is
    // not, and an unknown name stays fail-closed (#1272).
    final recovered = _specForText(selfName, currentLibrary);
    if (recovered != null) {
      final declaration = ArchetypeParser.parse(recovered);
      if (declaration != null && declaration.kind == ArchetypeKind.value) {
        return _intentEncodability(
          recovered.thisType,
          currentLibrary: recovered.library,
          visited: visited,
        );
      }
      if (declaration != null && declaration.kind == ArchetypeKind.entity) {
        return (encodable: false, entity: true);
      }
    }
    return (encodable: false, entity: false);
  }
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
    final writtenArguments = _typeArguments(sourceText);
    String? writtenAt(int index) =>
        index < writtenArguments.length ? writtenArguments[index] : null;
    if (args.isEmpty) return (encodable: true, entity: false);
    if (display != 'Map' && display != 'List') {
      return (encodable: false, entity: false);
    }
    // `Map<K, V>`: the key must be a String (or the top type, which
    // `jsonEncode` coerces to a string key); the value recurses.
    // `List<T>`: the single element recurses.
    if (display == 'Map') {
      if (args.length != 2) return (encodable: false, entity: false);
      final key = (writtenAt(0) ?? args[0].getDisplayString()).replaceAll(
        r'$',
        '',
      );
      if (const {'String', 'Object', 'Object?'}.contains(key)) {
        if (_isCollectionType(args[1])) {
          return (encodable: false, entity: false);
        }
        return _intentEncodability(
          args[1],
          currentLibrary: currentLibrary,
          visited: visited,
          written: writtenAt(1),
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
      written: writtenAt(0),
    );
  }
  // A `@ZorphyValue` DTO is a canonical command payload whether it is
  // declared in this library or IMPORTED (#1272): the generated value carries
  // its own `toWire`/`fromWire`, so an intent in library B can carry a value
  // from library A (same package or a foreign package) exactly as it carries a
  // local one. The old locality refusal assumed the composer's `knownNodes`
  // was the only way the codec could classify a nested node; the field's wire
  // metadata now records an imported contract too (see `_unresolvedWireTypes`).
  if (element is ClassElement) {
    final declaration = ArchetypeParser.parse(element);
    if (declaration == null) {
      // A GENERATED archetype class carries no annotation of its own: the
      // SPEC (`$Value`) in the same library does. Recover it so a foreign
      // package's generated value is judged exactly like its spec (#1272).
      final spec = _generatedSpec(element);
      if (spec != null) {
        return _intentEncodability(
          spec.thisType,
          currentLibrary: spec.library,
          visited: visited,
        );
      }
    }
    if (declaration != null && declaration.kind == ArchetypeKind.value) {
      // A `@ZorphyUnion` is a canonical command payload when every variant it
      // dispatches to is one: the root's `fromWire` dispatches on the tag and
      // each variant decodes through its own value codec (#1272).
      if (declaration.isUnion) {
        final key = _qualifiedName(element);
        if (visited.contains(key)) return (encodable: true, entity: false);
        visited = {...visited, key};
        final variants = ArchetypeParser.unionVariants(element);
        if (variants.isEmpty) return (encodable: false, entity: false);
        for (final variant in variants) {
          final variantDeclaration = ArchetypeParser.parse(variant);
          if (variantDeclaration == null) {
            // The resolver lowers an unannotated factory target to a
            // synthetic value leaf, so its payload is checked like one.
            final verdict = _payloadEncodability(variant, visited: visited);
            if (!verdict.encodable) return (encodable: false, entity: false);
            continue;
          }
          final verdict = _intentEncodability(
            variant.thisType,
            currentLibrary: currentLibrary,
            visited: visited,
          );
          if (!verdict.encodable) return (encodable: false, entity: false);
        }
        return (encodable: true, entity: false);
      }
      return _payloadEncodability(element, visited: visited);
    }
    if (declaration != null && declaration.kind == ArchetypeKind.entity) {
      return (encodable: false, entity: true);
    }
  }
  // Anything else is an unknown class with no canonical command form.
  return (encodable: false, entity: false);
}

/// Whether [element]'s own payload is canonical-JSON encodable, treating it
/// as a value DTO: every declared field recurses through
/// [_intentEncodability] with cycle protection keyed by the qualified name.
///
/// Shared by a declared `@ZorphyValue` and an unannotated `@ZorphyUnion`
/// variant (which the resolver lowers to a synthetic value leaf).
({bool encodable, bool entity}) _payloadEncodability(
  ClassElement element, {
  Set<String> visited = const {},
}) {
  // A generic payload has no addressable codec: a static `fromWire` cannot
  // name class type parameters (`Box<T>.fromWire` is not valid Dart), the same
  // fail-closed rule `_wireElementTypes` applies. Never accept one just
  // because its fields happen to look encodable (#1272).
  if (element.typeParameters.isNotEmpty) {
    return (encodable: false, entity: false);
  }
  final key = _qualifiedName(element);
  if (visited.contains(key)) return (encodable: true, entity: false);
  final next = {...visited, key};
  for (final field in element.fields) {
    if (field.isStatic) continue;
    final verdict = _intentEncodability(
      field.type,
      currentLibrary: element.library,
      visited: next,
      written: declaredTypeText(field.type, field.firstFragment),
    );
    if (!verdict.encodable) return (encodable: false, entity: false);
  }
  return (encodable: true, entity: false);
}

/// Whether [type] is a `List`/`Set`/`Map`/`Iterable` (a nested collection
/// element the boundary codec cannot recurse element codecs through).
bool _isCollectionType(DartType type) {
  final element = type.element;
  return element != null &&
      const {'List', 'Set', 'Map', 'Iterable'}.contains(element.name);
}

/// The top-level type arguments written in [text] (`List<A, B>` -> `[A, B]`),
/// or empty when it has none.
///
/// Shares [splitTypeArguments] with the canonical JSON allowlist so both read
/// a nested type the same way; a trailing `?` is the field's nullability, not
/// part of the arguments.
List<String> _typeArguments(String text) {
  var source = text.trim();
  if (source.endsWith('?')) {
    source = source.substring(0, source.length - 1).trim();
  }
  final open = source.indexOf('<');
  if (open < 0 || !source.endsWith('>')) return const [];
  return splitTypeArguments(source.substring(open + 1, source.length - 1));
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

/// The names of types written in [type] that this build could not resolve but
/// whose archetype SPEC is a `@ZorphyValue`/`@ZorphyUnion` (arrrrny/zorphy#1272).
///
/// Same same-phase-output problem as [_unresolvedWireInterfaceCodecs]: a
/// generated value declared in a sibling library's `.zorphy.dart` part is
/// unreadable while the importer resolves, so [_wireElementTypes] cannot see
/// its `fromWire`. The SPEC (`$Value`) does resolve, and a value/union always
/// generates the wire contract, so the written text is recorded as a nested
/// node. Keyed by what the source wrote (`p.Value`), the text the boundary
/// codec classifies.
Set<String> _unresolvedWireTypes(
  DartType type,
  Fragment fragment,
  LibraryElement library,
) {
  final unresolved = _unresolvedTypeReferences(type, fragment);
  if (unresolved.isEmpty) return const {};
  final scope = library.firstFragment.scope;
  final names = <String>{};
  for (final reference in unresolved) {
    final spec = _specFor(reference, scope);
    if (spec is! ClassElement) continue;
    // A generic root's codec is not addressable by name (see
    // `_wireElementTypes`), so it is never recorded as a nested node.
    if (spec.typeParameters.isNotEmpty) continue;
    final declaration = ArchetypeParser.parse(spec);
    // `@ZorphyUnion` lowers to `value`, so one test covers both.
    if (declaration == null || declaration.kind != ArchetypeKind.value) {
      continue;
    }
    names.add(_writtenText(reference));
  }
  return Set.unmodifiable(names);
}

/// The archetype SPEC of a generated archetype class: `$<name>` in the same
/// library's scope, when [element] is the clean generated class (which carries
/// no annotation itself, #1272).
ClassElement? _generatedSpec(ClassElement element) {
  final name = element.name;
  if (name == null || name.isEmpty || name.startsWith(r'$')) return null;
  final spec = element.library.firstFragment.scope.lookup('\$$name').getter;
  return spec is ClassElement ? spec : null;
}

/// The archetype spec `$<name>` of [reference], resolved through [scope] or,
/// for a prefixed reference, through that prefix's namespace.
ClassElement? _specFor(_UnresolvedReference reference, Scope scope) {
  final namespace = _namespaceOf(reference.qualifier, scope);
  if (namespace == null) return null;
  final spec = namespace.lookup('\$${reference.name}').getter;
  return spec is ClassElement ? spec : null;
}

/// The archetype spec `$<name>` a written type [text] names, resolved through
/// [library]'s own scope (the same recovery [_specFor] does for a field's
/// fragment, for callers that only carry the analyzer's display text).
ClassElement? _specForText(String text, LibraryElement? library) {
  if (library == null) return null;
  var name = text.trim();
  if (name.endsWith('?')) name = name.substring(0, name.length - 1).trim();
  final open = name.indexOf('<');
  if (open >= 0) name = name.substring(0, open).trim();
  while (name.startsWith(r'$')) {
    name = name.substring(1);
  }
  final dot = name.lastIndexOf('.');
  final qualifier = dot < 0 ? '' : name.substring(0, dot);
  final bare = dot < 0 ? name : name.substring(dot + 1);
  if (bare.isEmpty) return null;
  return _specFor((
    qualifier: qualifier,
    name: bare,
  ), library.firstFragment.scope);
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
