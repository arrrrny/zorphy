/// Reads the v3 archetype annotations of one class element.
///
/// This is the only place the parser touches `ConstantReader`: every value is
/// read with `peek()` so an unset argument stays `null` instead of throwing,
/// exactly like `AnnotationParser` does for the legacy annotations.
///
/// A class carries at most ONE archetype annotation; when it carries more,
/// the first match in [ZorphyArchetype.all] wins.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:logging/logging.dart';
import 'package:source_gen/source_gen.dart';

import 'declared_type_text.dart';
import 'polymorphic_ir.dart';

part 'archetype_parser_resolution.dart';
part 'archetype_parser/model.dart';

/// Non-fatal parser diagnostics (a dropped unnamed redirecting factory).
///
/// Routed through `package:logging` instead of `print` so a build integration
/// or a test can listen on [Logger.root] and assert them (#1269).
final Logger _log = Logger('zorphy.parser');

/// Reads archetype declarations off class elements.
final class ArchetypeParser {
  const ArchetypeParser._();

  /// Parses [element]'s archetype annotation, or `null` when the class
  /// carries none of the five v3 annotations.
  static ArchetypeDeclaration? parse(ClassElement element) {
    for (final archetype in ZorphyArchetype.all) {
      final annotation = archetype.checker.firstAnnotationOf(element);
      if (annotation == null) continue;
      return _read(element, annotation, archetype);
    }
    return null;
  }

  /// Annotated classes paired with their parsed declarations.
  static List<(ClassElement, ArchetypeDeclaration)> annotatedDeclarations(
    LibraryElement library,
  ) {
    final annotated = <(ClassElement, ArchetypeDeclaration)>[];
    for (final element in library.classes) {
      final declaration = parse(element);
      if (declaration != null) annotated.add((element, declaration));
    }
    return annotated;
  }

  /// Parses one library into the immutable declaration bundle shared by roots.
  static ArchetypeLibraryIr parseLibrary(LibraryElement library) {
    return ArchetypeLibraryIr(
      library: library,
      declarations: List.unmodifiable(annotatedDeclarations(library)),
    );
  }

  static ArchetypeDeclaration _read(
    ClassElement element,
    DartObject annotation,
    ZorphyArchetype archetype,
  ) {
    final reader = ConstantReader(annotation);
    final principalKeyFields = _readSymbolFields(reader.peek('principalKey'));

    final migrateSymbol = reader.peek('migrateWireName');
    final migrateWireName = migrateSymbol == null || migrateSymbol.isNull
        ? null
        : migrateSymbol.objectValue.toSymbolValue();

    return ArchetypeDeclaration(
      archetype: archetype,
      principalKeyFields: principalKeyFields,
      isUnion: identical(archetype, ZorphyArchetype.union),
      discriminator: reader.peek('discriminator')?.stringValue ?? 'kind',
      replaySafe: reader.peek('replaySafe')?.boolValue,
      name: reader.peek('name')?.stringValue,
      identityFields: _readSymbolFields(reader.peek('identity')),
      explicitSubTypes: _readExplicitSubTypes(reader),
      indexes: _readIndexes(element),
      schemaVersion: reader.peek('schemaVersion')?.intValue ?? 1,
      migrateWireName: migrateWireName,
    );
  }

  /// Reads a `Symbol`/`List<Symbol>` annotation argument in BOTH legal shapes
  /// into an ordered name list: `#id` is `['id']`, `[#sellerId, #sku]` keeps the
  /// declared order (issue #843, reused by `identity` in #1273).
  ///
  /// `null`, an absent value and an explicitly `null` key all lower to the
  /// empty list. A non-symbol entry is dropped rather than stringified, so
  /// `[#a, 123]` reads as `['a']`; when no valid component remains the empty
  /// list fails the resolver's E001 exactly like an undeclared key.
  static List<String> _readSymbolFields(ConstantReader? reader) {
    if (reader == null || reader.isNull) return const [];
    final value = reader.objectValue;
    final entries = value.toListValue();
    if (entries != null) {
      return List.unmodifiable([
        for (final entry in entries)
          if (!entry.isNull && (entry.type?.isDartCoreSymbol ?? false))
            entry.toSymbolValue(),
      ]);
    }
    if (!(value.type?.isDartCoreSymbol ?? false)) return const [];
    return List.unmodifiable([value.toSymbolValue()]);
  }

  /// Reads every repeatable `@ZorphyIndex` on [element], in declaration
  /// order, into the IR the resolver carries (issue #996).
  ///
  /// Unlike `principalKey`, a malformed component is NOT silently dropped: the
  /// valid components are kept and the index is flagged [ZorphyIndexIr.malformed]
  /// so the resolver reports it as ZORPHY_E007, and an index with no valid
  /// component is kept (with an empty list) for the same reason.
  static List<ZorphyIndexIr> _readIndexes(ClassElement element) {
    final indexes = <ZorphyIndexIr>[];
    for (final annotation in zorphyIndexChecker.annotationsOf(element)) {
      final reader = ConstantReader(annotation);
      final declaredName = reader.peek('name')?.stringValue;
      final declaredPaths = reader
          .peek('nestedPaths')
          ?.objectValue
          .toListValue();
      final (fields, malformed) = declaredPaths != null
          ? _readIndexPathComponents(declaredPaths)
          : _readIndexComponents(reader.peek('declared'));
      indexes.add(
        ZorphyIndexIr(
          name: declaredName == null || declaredName.isEmpty
              ? null
              : declaredName,
          fields: fields,
          unique: reader.peek('unique')?.boolValue ?? false,
          malformed: malformed,
        ),
      );
    }
    return List<ZorphyIndexIr>.unmodifiable(indexes);
  }

  /// Reads the `List<String> paths` of `@ZorphyIndex.path([...])` (issue #1275).
  ///
  /// A path is a dot-separated getter chain (`'current.observedAtMillis'`).
  /// A non-string entry or an empty segment flags the index malformed so the
  /// resolver reports ZORPHY_E007 instead of narrowing it silently.
  static (List<String>, bool) _readIndexPathComponents(List<DartObject> paths) {
    final fields = <String>[];
    var malformed = false;
    for (final entry in paths) {
      final path = entry.type?.isDartCoreString ?? false
          ? ConstantReader(entry).stringValue
          : null;
      if (path == null ||
          path.isEmpty ||
          path.split('.').any((s) => s.isEmpty)) {
        malformed = true;
        continue;
      }
      fields.add(path);
    }
    return (List.unmodifiable(fields), malformed);
  }

  /// Reads a `@ZorphyIndex` component value in BOTH legal shapes — a `Symbol`
  /// (`#price`) and an ordered `List<Symbol>` (`[#sellerId, #sku]`) — and
  /// reports whether any entry was NOT a symbol.
  ///
  /// [ZorphyIndex.componentSymbols] rejects the malformed shape at runtime;
  /// the generator's constant reader cannot throw, so it keeps the valid
  /// entries and lets the resolver diagnose the invalid ones instead of
  /// narrowing the index silently.
  static (List<String>, bool) _readIndexComponents(ConstantReader? reader) {
    if (reader == null || reader.isNull) return (const [], false);
    final value = reader.objectValue;
    bool isSymbol(DartObject entry) =>
        !entry.isNull && (entry.type?.isDartCoreSymbol ?? false);
    final entries = value.toListValue();
    if (entries != null) {
      final fields = <String>[];
      var malformed = false;
      for (final entry in entries) {
        final symbol = entry.toSymbolValue();
        if (isSymbol(entry) && symbol != null) {
          fields.add(symbol);
        } else {
          malformed = true;
        }
      }
      return (List.unmodifiable(fields), malformed);
    }
    if (!isSymbol(value)) return (const [], true);
    return (List.unmodifiable([value.toSymbolValue()!]), false);
  }

  /// Reads the `explicitSubTypes` (`List<Type>`) of an annotation into class
  /// elements, or an empty list when unset. Each entry must name a class.
  static List<ClassElement> _readExplicitSubTypes(ConstantReader reader) {
    final list = reader.peek('explicitSubTypes');
    if (list == null || list.isNull) return const <ClassElement>[];
    final types = <ClassElement>[];
    for (final value in list.listValue) {
      final type = value.toTypeValue();
      final element = type?.element;
      if (element is ClassElement) types.add(element);
    }
    return types;
  }

  // The resolution half (union variants / user members / member bodies) lives
  // in `archetype_parser_resolution.dart` as `ArchetypeResolution`; these
  // delegates keep every public static entry point on `ArchetypeParser` so the
  // parser API is byte-for-byte identical (issue #1344).
  static List<ClassElement> unionVariants(ClassElement element) =>
      ArchetypeResolution.unionVariants(element);

  static List<ZorphyVariantFactoryIr> unionVariantFactories(
    ClassElement element,
  ) => ArchetypeResolution.unionVariantFactories(element);

  static Set<String> unionVariantsWithoutFromTrusted(
    Iterable<ClassElement> variants,
  ) => ArchetypeResolution.unionVariantsWithoutFromTrusted(variants);

  static List<ZorphyUserMemberIr> unionUserMembers(
    ClassElement element,
    Map<String, ZorphyMemberBody> bodyByName,
  ) => ArchetypeResolution.unionUserMembers(element, bodyByName);

  static ZorphyUserParamIr userParam(FormalParameterFragment fragment) =>
      ArchetypeResolution.userParam(fragment);

  static Map<String, ZorphyMemberBody> classMemberBodies(
    ClassElement element,
  ) => ArchetypeResolution.classMemberBodies(element);
}
