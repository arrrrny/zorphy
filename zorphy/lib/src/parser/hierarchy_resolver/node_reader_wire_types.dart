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
Set<String> _wireElementTypes(DartType type) {
  final names = <String>{};
  void walk(DartType current) {
    final element = current.element;
    if (element is InterfaceElement && _declaresWireContract(element)) {
      final name = _typeText(current);
      if (name.isNotEmpty) names.add(name);
    }
    if (element is ClassElement) {
      // A sibling's generated part is a same-phase output this session cannot
      // read (#1257), so the spec's clean name stands in for the wire class it
      // will declare: the emitted code compiles against it once the part
      // exists (arrrrny/zorphy#1277).
      final name =
          _valueWirePair(element)?.wire.name ?? _samePhaseWireName(element);
      if (name != null && name.isNotEmpty) names.add(name);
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
  final clean = _cleanArchetypeName(spec.name ?? '');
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
  final clean = _cleanArchetypeName(name);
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
    if (_cleanArchetypeName(candidate.name ?? '') != name) continue;
    final declaration = ArchetypeParser.parse(candidate);
    if (declaration != null && declaration.kind == ArchetypeKind.value) {
      return candidate;
    }
  }
  return null;
}

/// [name] without its leading `$`/`$$` generator prefix.
///
/// Deliberately NOT [_cleanName] (which removes every `$`): an archetype name
/// is a Dart identifier, where `$` is legal INSIDE a name (`$Foo$Bar` is a
/// spec named `Foo$Bar`), and this result is matched EXACTLY against a
/// generated class name. Stripping an interior `$` would make that match
/// impossible, so only the leading generator prefixes are removed.
String _cleanArchetypeName(String name) {
  var clean = name;
  while (clean.startsWith(r'$')) {
    clean = clean.substring(1);
  }
  return clean;
}
