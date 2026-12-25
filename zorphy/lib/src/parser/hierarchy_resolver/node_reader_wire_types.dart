/// Wire element names: which types in a field's type tree the boundary codec
/// must decode through their own codec, and the `@ZorphyValue` spec/wire-class
/// pair that gives an imported value its clean wire name.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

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
///
/// A field may name a `@ZorphyValue`'s `$` spec (`$ScrapeTarget`) while the
/// wire contract lives on the generated class beside it (`ScrapeTarget`).
/// The codec classifies by the CLEAN name, so the generated class's name is
/// recorded too (arrrrny/zorphy#1277).
Set<String> _wireElementTypes(DartType type, {String? written}) {
  final names = <String>{};
  for (final (current, name) in _writtenTypeTree(type, written)) {
    final element = current.element;
    if (element is InterfaceElement && _declaresWireContract(element)) {
      if (name.isNotEmpty) names.add(name);
    }
    if (element is ClassElement) {
      // A sibling's generated part is a same-phase output this session cannot
      // read (#1257), so the spec's clean name stands in for the wire class it
      // will declare: the emitted code compiles against it once the part
      // exists (arrrrny/zorphy#1277). The written qualifier is kept, because
      // the generated part resolves the name against this library's imports.
      // A VALUE or an ENTITY spec both resolve to their clean wire class
      // (#1357): the value-only helpers below miss an entity spec, which the
      // boundary codec must still classify as a nested node.
      final wire =
          _valueWirePair(element)?.wire.name ??
          _samePhaseWireName(element) ??
          _entitySpecWireName(element);
      if (wire != null && wire.isNotEmpty) {
        final qualifier = _qualifierOf(name);
        names.add(qualifier.isEmpty ? wire : '$qualifier.$wire');
      }
    }
  }
  return Set.unmodifiable(names);
}

/// The clean wire name a `$`-spec ENTITY records as a nested node (#1357).
///
/// `_wireElementTypes` must record a field typed as a foreign entity's `$`
/// spec as a nested node and decode it through that entity's own `fromWire`,
/// exactly like a value. The spec path used above (`_valueWirePair`,
/// `_samePhaseWireName`) is value-only, so an entity spec fell through to
/// `null`: the codec classified the field as a scalar and emitted a plain
/// `_boundaryAs` cast that rejects the wire map (arrrrny/zorphy#1357 — the
/// fetch checkpoint's foreign `$ScrapeTarget` field). This resolves the entity
/// spec's clean generated class — which declares the wire contract — and
/// records its name. The refusal stays fail-closed: nothing is recorded unless
/// that class declares the contract (readable) or the library declares the
/// part that will generate it (same-phase, non-generic).
String? _entitySpecWireName(ClassElement element) {
  final declaration = ArchetypeParser.parse(element);
  if (declaration == null || declaration.kind != ArchetypeKind.entity) {
    return null;
  }
  final readable = _generatedWireClass(element);
  if (readable != null) return readable.name;
  return _entitySamePhaseWireName(element);
}

/// The same-phase counterpart of [_entitySpecWireName] for an entity spec whose
/// generated class is absent from the library scope this session (#1257/#1277).
String? _entitySamePhaseWireName(ClassElement element) {
  if (element.typeParameters.isNotEmpty) return null;
  final name = element.name ?? '';
  if (!name.startsWith(r'$')) return null;
  final clean = _cleanName(name);
  if (clean.isEmpty) return null;
  for (final candidate in element.library.classes) {
    if (candidate == element) continue;
    if (candidate.name == clean) return null;
  }
  if (!_declaresGeneratedPart(element)) return null;
  return clean;
}

/// The `@ZorphyValue` spec [element] belongs to and the class carrying its
/// generated wire contract, when both resolve.
///
/// A consumer may name either the `$`-prefixed spec (`$ScrapeTarget`) or the
/// generated class (`ScrapeTarget`); the archetype annotation lives only on
/// the spec, and the `.zorphy.dart` part that emits `fromWire`/`toWire` is
/// part of the same library. Resolving the pair through the analyzer's
/// library is what lets a value imported from another package be classified
/// exactly like a locally declared one (arrrrny/zorphy#1277).
({ClassElement spec, ClassElement wire})? _valueWirePair(ClassElement element) {
  final declaration = ArchetypeParser.parse(element);
  if (declaration != null) {
    if (declaration.kind != ArchetypeKind.value) return null;
    final wire = _generatedWireClass(element);
    return wire == null ? null : (spec: element, wire: wire);
  }
  // The generated spelling: find the annotated `$` spec it was emitted from.
  final spec = _valueSpecFor(element);
  if (spec == null || !_declaresWireContract(element)) return null;
  return (spec: spec, wire: element);
}

/// The class carrying [spec]'s generated wire contract: [spec] itself when it
/// declares one (an annotated class with no `$` split), else its clean-name
/// sibling in the same library.
ClassElement? _generatedWireClass(ClassElement spec) {
  if (_declaresWireContract(spec)) return spec;
  final clean = _cleanName(spec.name);
  if (clean.isEmpty) return null;
  for (final candidate in spec.library.classes) {
    if (candidate == spec) continue;
    if (candidate.name == clean && _declaresWireContract(candidate)) {
      return candidate;
    }
  }
  return null;
}

/// The clean name of the wire class [element]'s generated part will declare,
/// when that part is a same-phase output this session cannot read.
///
/// build_runner refuses to serve a sibling library's generated part while its
/// importers resolve (`isReadableId` rejects a same-phase output), so the wire
/// class is simply absent from [ClassElement.library]'s classes. Its name is
/// still the spec's clean name, and the emitted code addresses it once the
/// build writes the part, so the `$` spec spelling is accepted from the spec
/// alone (mirroring the imported-union-root recovery of #1257).
///
/// Only an ABSENT class qualifies, only for a non-generic spec, and only when
/// the library DECLARES the generated part: a readable class with the clean
/// name that declares no wire contract keeps the fail-closed refusal, a
/// generic spec's generated class cannot declare a static `fromWire` at all
/// ([_declaresWireContract]), and an absent class in a library with no part is
/// no evidence that one will ever be written (arrrrny/zorphy#1277 review).
String? _samePhaseWireName(ClassElement element) {
  if (element.typeParameters.isNotEmpty) return null;
  final declaration = ArchetypeParser.parse(element);
  if (declaration == null || declaration.kind != ArchetypeKind.value) {
    return null;
  }
  final name = element.name ?? '';
  if (!name.startsWith(r'$')) return null;
  final clean = _cleanName(name);
  if (clean.isEmpty) return null;
  for (final candidate in element.library.classes) {
    if (candidate == element) continue;
    if (candidate.name == clean) return null;
  }
  if (!_declaresGeneratedPart(element)) return null;
  return clean;
}

/// Whether [element]'s library declares a `.zorphy.dart` part.
///
/// An absent clean-name class alone does not prove a same-phase output: a
/// spec with no generated part at all would be accepted on that assumption
/// and the emitted intent would address a `fromWire` that never exists. The
/// `part` directive is source-declared, so it stays visible even while
/// build_runner refuses to serve the part itself. A `part` directive belongs
/// to the library that owns it and the shared part builder names its output
/// `<input>.zorphy.dart`, so any declared `.zorphy.dart` part IS this
/// library's generated part.
bool _declaresGeneratedPart(ClassElement element) {
  for (final fragment in element.library.fragments) {
    for (final include in fragment.partIncludes) {
      final uri = include.uri;
      if (uri is DirectiveUriWithRelativeUriString &&
          uri.relativeUriString.endsWith('.zorphy.dart')) {
        return true;
      }
    }
  }
  return false;
}

/// The `@ZorphyValue` spec [generated] was emitted from, resolved by clean
/// name in the same library.
ClassElement? _valueSpecFor(ClassElement generated) {
  final name = generated.name ?? '';
  if (name.isEmpty) return null;
  for (final candidate in generated.library.classes) {
    if (candidate == generated) continue;
    if (_cleanName(candidate.name) != name) continue;
    final declaration = ArchetypeParser.parse(candidate);
    if (declaration != null && declaration.kind == ArchetypeKind.value) {
      return candidate;
    }
  }
  return null;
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
