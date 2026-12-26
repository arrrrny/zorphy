part of 'shared_part_builder.dart';

/// The `// ignore_for_file` header `PartBuilder` used to prepend.
///
/// Without this every consumer would lint generated code it cannot edit, under
/// its own `analysis_options.yaml`. A comment is not a directive, so it does
/// not disturb the `part of` header the file carries.
///
/// `UNNECESSARY_CAST` is deliberately NOT suppressed (issue #1113): a cast the
/// analyzer can prove redundant is an emitter defect, and AGENTS.md §3.2
/// requires the emitted code to be clean of it without a blanket ignore.
String _withLintHeader(String output) =>
    '// ignore_for_file: type=lint\n'
    '$output';

/// The language version of the package that owns [inputId], or null when the
/// package config does not list it.
///
/// [PackageConfig.packageOf] resolves FILESYSTEM uris against each package's
/// root directory, but a build asset's [AssetId.uri] is a `package:` uri (or
/// `asset:` outside `lib/`), which it always answers null for. The null then
/// silently fell back to [DartFormatter.latestLanguageVersion], so the part was
/// written in the latest style while a consumer on an older language version
/// re-formatted it (issue #1232). The asset already carries its package name,
/// so look that up directly.
@visibleForTesting
LanguageVersion? languageVersionOf(
  PackageConfig packageConfig,
  AssetId inputId,
) => packageConfig[inputId.package]?.languageVersion;

/// The language version to format generated parts at (#1358).
///
/// `dart_style 3.1.14` — what pub resolves for zorpHy — diverges from the
/// repo's `dart format` below language version 3.13: at <= 3.12 it collapses
/// long `expected:` / `List.unmodifiable([...])` constructs where the SDK
/// formatter splits them, so a consumer on an older language version
/// regenerated a part its own `dart format` rewrote and the repo's
/// --set-exit-if-changed gate went red (#1358). Formatting at >= 3.13
/// reproduces the SDK canonical (verified byte-identical to the repo formatter
/// at 3.13/3.14) and, because formatting adds no syntax, stays valid at the
/// consumer's language version. Format at max(consumer, 3.13); a 3.13+
/// consumer is unchanged.
@visibleForTesting
Version canonicalFormatVersion(LanguageVersion? languageVersion) {
  if (languageVersion == null) return DartFormatter.latestLanguageVersion;
  final below313 =
      languageVersion.major < 3 ||
      (languageVersion.major == 3 && languageVersion.minor < 13);
  final target = below313 ? LanguageVersion(3, 13) : languageVersion;
  return Version.parse('${target.major}.${target.minor}.0');
}

/// Formats assembled generated source so the written part is a fixed point of
/// [DartFormatter] (issue #584).
///
/// The composer emits each fragment already formatted, but joins them with a
/// blank line and the `part of` header adds another, leaving two blank lines
/// between top-level declarations. Formatting the whole library once at the
/// write boundary collapses that to the canonical layout, so a regeneration is
/// a byte-clean no-op against the committed part.
///
/// [languageVersion] is the consumer's resolved language version (from its
/// package config); it is formatted at [canonicalFormatVersion] of it — at
/// least 3.13 (#1358) — falling back to [DartFormatter.latestLanguageVersion]
/// only when the lookup fails, matching dart_style's CLI resolution so the
/// consumer's own `dart format` produces the same bytes (#585).
///
/// Both [FormatterException] (the source is not a parseable library — never
/// expected for a composed part) and [UnexpectedOutputException] (the
/// formatter's internal "only whitespace changed" sanity check failed) fall
/// back to the raw source rather than failing the build.
String _format(String source, {LanguageVersion? languageVersion}) {
  final version = canonicalFormatVersion(languageVersion);
  try {
    return DartFormatter(languageVersion: version).format(source);
  } on FormatterException {
    return source;
  } on UnexpectedOutputException {
    return source;
  }
}

/// The CONCRETE node names whose `<Name>MockData` [library] can actually
/// NAME through its imports.
///
/// The mock seeder calls the factory by its unqualified top-level name, so a
/// contract is only seedable when that name is in scope. An import
/// combinator can bring the node's class in while hiding its MockData
/// (`import 'load_phase.dart' show LoadPhase`), and the generated part would
/// then reference a class the library cannot see. A node declared by
/// [library] itself is always visible; an imported node must be reachable
/// through an import directive (and its export chain) whose combinators leave
/// `<Name>MockData` visible.
@visibleForTesting
Set<String> visibleMockContracts(LibraryElement library, PolymorphicIr ir) => {
  for (final node in ir.nodes.values)
    if (_mockFactoryVisible(library, node)) node.cleanName,
};

bool _mockFactoryVisible(LibraryElement library, ZorphyNodeIr node) {
  final separator = node.qualifiedName.indexOf('#');
  // A hand-built IR carries no library identity: nothing is known to be
  // hidden, so the node stays a contract.
  if (separator < 0) return true;
  final declaringUri = node.qualifiedName.substring(0, separator);
  if (declaringUri == library.uri.toString()) return true;
  return _importableFrom(library, declaringUri, '${node.cleanName}MockData');
}

/// The archetype types declared OUTSIDE the resolved graph whose
/// `<Name>MockData` [library] can name (arrrrny/zorphy#1262).
///
/// The mock seeder seeds a field by recursion when its type is a bare `$`
/// contract, a contract of this run, or a registered interface. A field typed
/// with the CONCRETE class of an archetype generated in another package
/// (`ZfaMoney` from `zuraffa_core`) is none of those, so `MockData.single()`
/// refused it even though that package ships `ZfaMoneyMockData`.
///
/// The `$<Name>` contract is the archetype proof: the annotation lives on it,
/// never on the generated class. Both it and `<Name>MockData` are resolved in
/// [library]'s scope, so an import combinator hiding either name keeps the
/// type out of the set instead of emitting a reference that cannot compile.
@visibleForTesting
Set<String> foreignMockContracts(LibraryElement library, PolymorphicIr ir) {
  final prefix = '${library.uri}#';
  final known = {for (final node in ir.nodes.values) node.cleanName};
  final names = <String>{};
  for (final node in ir.nodes.values) {
    if (!node.qualifiedName.startsWith(prefix)) continue;
    for (final field in MockFixtureEmitter.payloadFields(node)) {
      for (final match in _typeIdentifiers.allMatches(field.type)) {
        final name = match.group(0)!;
        if (known.contains(name)) continue;
        if (_foreignMockSeeds(library, name)) names.add(name);
      }
    }
  }
  return Set.unmodifiable(names);
}

/// Every identifier in a type spelling (`List<ZfaMoney?>` → `List`, `ZfaMoney`).
final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');

/// The zorphy archetype base interfaces every generated concrete carries:
/// a value, an entity or a union root implements exactly one of them instead
/// of its `$` contract (arrrrny/zorphy#1301).
const Set<String> _archetypeBaseNames = {
  'ZorphyValueBase',
  'ZorphyEntityBase',
  'ZorphyUnionBase',
};

/// Whether [library] is the `zorphy_annotation` library that declares the
/// canonical archetype bases — the identity a generated concrete must
/// implement, not a foreign look-alike that merely shares the name.
bool _isCanonicalArchetypeBaseLibrary(LibraryElement library) =>
    library.uri.toString().startsWith('package:zorphy_annotation/');

/// Whether [concrete] is a zorphy-generated archetype: one of its supertypes
/// is a canonical zorphy base interface.
///
/// The bases are resolved from [concrete]'s own library scope, but a base
/// only counts when it is the canonical one declared by `zorphy_annotation`.
/// A foreign library can declare its own `ZorphyValueBase` and implement it
/// with a non-archetype class, which a name-only lookup would accept and
/// wrongly register (arrrrny/zorphy#1301 hardening) — so the declaring
/// library, not the resolved name, is the identity.
bool _isZorphyGeneratedArchetype(ClassElement concrete) {
  final scope = concrete.library.firstFragment.scope;
  final bases = <ClassElement>{};
  for (final name in _archetypeBaseNames) {
    final base = scope.lookup(name).getter;
    if (base is! ClassElement) continue;
    // Match the canonical base by declaring-library identity: a local
    // look-alike that shadows the real base in this scope is not one.
    if (!_isCanonicalArchetypeBaseLibrary(base.library)) continue;
    bases.add(base);
  }
  if (bases.isEmpty) return false;
  return concrete.allSupertypes.any((type) => bases.contains(type.element));
}

/// Whether [name], resolved in [library], is an archetype the foreign
/// `<Name>MockData` can honestly seed.
///
/// Three things must all hold, or registering the name emits a call that does
/// not compile:
///
/// - the field's CONCRETE class belongs to the `$<Name>` contract: a local
///   `class ZfaMoney {}` that shadows the imported archetype is a different
///   type, and the foreign MockData's value is not assignable to it;
/// - the MockData is the ARCHETYPE's own (declared beside the contract): a
///   consumer's same-named `class ZfaMoneyMockData {}` shadows the imported
///   one and carries none of the static seed builders;
/// - the MockData's seed builders return values ASSIGNABLE to the field's
///   resolved type: a consumer `class ZfaMoney implements $ZfaMoney` passes
///   the contract test, yet the imported `ZfaMoneyMockData.single()` returns
///   the foreign concrete class, which does not compile at that field;
/// - the MockData exposes the seed builders the mock seeder calls (`single`
///   for a required field, `maybeSingle` for a nullable one or a collection
///   element).
bool _foreignMockSeeds(LibraryElement library, String name) {
  final scope = library.firstFragment.scope;
  final fieldType = scope.lookup(name).getter;
  if (fieldType is! ClassElement) return false;
  final mock = scope.lookup('${name}MockData').getter;
  if (mock is! ClassElement) return false;
  // The contract may be hidden by a combinator that still exposes the
  // MockData, so fall back to the MockData's own library scope.
  final contract =
      scope.lookup('\$$name').getter ??
      mock.library.firstFragment.scope.lookup('\$$name').getter;
  if (contract is! ClassElement) return false;
  if (ArchetypeParser.parse(contract) == null) return false;
  if (mock.library != contract.library) return false;
  // A zorphy-generated concrete archetype does not implement its `$`
  // contract: the emitted class carries `ZorphyValueBase` /
  // `ZorphyEntityBase` / `ZorphyUnionBase` instead
  // (`final class ZfaMoney implements ZorphyValueBase, ...`), so the contract
  // check alone would reject a real generated foreign archetype
  // (arrrrny/zorphy#1301). Accept the concrete when it is the contract, a
  // subtype of it, or a zorphy-generated archetype; the assignability check
  // below still proves the seed fits the field.
  final implementsContract =
      fieldType == contract ||
      fieldType.allSupertypes.any((type) => type.element == contract);
  if (!implementsContract && !_isZorphyGeneratedArchetype(fieldType)) {
    return false;
  }
  final single = mock.getMethod('single');
  final maybeSingle = mock.getMethod('maybeSingle');
  if (single == null || !single.isStatic) return false;
  if (maybeSingle == null || !maybeSingle.isStatic) return false;
  // Sharing the contract is not enough: the seed's static type must reach
  // the field's type. `maybeSingle` may answer `null` (the seeder only uses
  // it where a `null` can be carried), so its non-null payload is judged.
  final typeSystem = library.typeSystem;
  final resolved = fieldType.thisType;
  if (!typeSystem.isSubtypeOf(single.returnType, resolved)) return false;
  return typeSystem.isSubtypeOf(
    typeSystem.promoteToNonNull(maybeSingle.returnType),
    resolved,
  );
}

/// The node names [library] can actually ADDRESS in its own source.
///
/// [ArchetypeComposer] treats a field whose type name is in this set as a
/// nested node, so the set must only contain names that really denote the
/// archetype from [library]. Two things can break that, and both are filtered
/// here:
///
/// - an import or export combinator (`hide Sibling`, `show Other`) can keep
///   the declaring library in the resolved closure while hiding the name;
/// - a same-named declaration can SHADOW the archetype, so the name resolves
///   to a class with no codec at all and the generated part would call
///   `toWire`/`fromWire` on it.
///
/// A node declared by [library] itself is always addressable. An imported
/// node must be reachable through an import directive (and its export chain)
/// whose combinators leave the name visible, and the library's scope must not
/// resolve that name to a different declaration. A name that resolves to
/// NOTHING is kept: in a real build a sibling's generated part is an output of
/// the same phase and unreadable, so the clean class a field names does not
/// resolve even though the archetype is exactly what the field means.
@visibleForTesting
Set<String> visibleNodeNames(LibraryElement library, PolymorphicIr ir) => {
  for (final node in ir.nodes.values)
    if (_nodeNameVisible(library, node)) node.cleanName,
};

bool _nodeNameVisible(LibraryElement library, ZorphyNodeIr node) {
  final separator = node.qualifiedName.indexOf('#');
  if (separator < 0) return true;
  final declaringUri = node.qualifiedName.substring(0, separator);
  if (declaringUri == library.uri.toString()) return true;
  final name = node.cleanName;
  if (!_importableFrom(library, declaringUri, name)) return false;
  final resolved = library.firstFragment.scope.lookup(name).getter;
  if (resolved == null) return true;
  return resolved.library?.uri.toString() == declaringUri;
}

/// Whether [name], declared by the library at [declaringUri], reaches
/// [library] through one of its imports: the import's own combinators must
/// leave it visible, and the imported library's export chain must carry it
/// to the declaring library (honoring every export's combinators).
bool _importableFrom(LibraryElement library, String declaringUri, String name) {
  for (final fragment in library.fragments) {
    for (final import in fragment.libraryImports) {
      final imported = import.importedLibrary;
      if (imported == null) continue;
      if (!_combinatorsExpose(import.combinators, name)) continue;
      if (_exportsName(imported, declaringUri, name)) return true;
    }
  }
  return false;
}

/// Whether [combinators] leave the top-level [name] visible: a `hide` of it
/// wins, and a `show` (when present) has to list it.
bool _combinatorsExpose(List<NamespaceCombinator> combinators, String name) {
  var shown = true;
  for (final combinator in combinators) {
    if (combinator is ShowElementCombinator) {
      shown = shown && combinator.shownNames.contains(name);
    } else if (combinator is HideElementCombinator &&
        combinator.hiddenNames.contains(name)) {
      return false;
    }
  }
  return shown;
}

/// Whether [library]'s exported namespace can carry [name] from
/// [declaringUri], following export directives (and their combinators).
bool _exportsName(
  LibraryElement library,
  String declaringUri,
  String name, [
  Set<String>? seen,
]) {
  if (library.uri.toString() == declaringUri) return true;
  seen ??= <String>{};
  if (!seen.add(library.uri.toString())) return false;
  for (final fragment in library.fragments) {
    for (final export in fragment.libraryExports) {
      final exported = export.exportedLibrary;
      if (exported == null) continue;
      if (!_combinatorsExpose(export.combinators, name)) continue;
      if (_exportsName(exported, declaringUri, name, seen)) return true;
    }
  }
  return false;
}
