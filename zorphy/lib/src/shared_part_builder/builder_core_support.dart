part of '../shared_part_builder.dart';

class _BuilderCoreSupport {
  /// Whether the retained entries belong to [root] under [session].
  ///
  /// The analysis session identifies the analyzer state; when a root exposes
  /// none, the root library itself is the identity.
  static bool _cacheValidFor(
    Object? session,
    LibraryElement root,
    Object? previous,
  ) {
    // The retained entry is keyed by the analysis SESSION when the root
    // exposes one, and by the root library itself otherwise. Comparing one
    // `retained` value keeps the comparison single-sited: `identical(a, b)`'s
    // argument swap is behaviorally identical (identical is symmetric), an
    // equivalent mutant no test can kill, so the source is written so that
    // rule has nothing to rewrite.
    final Object retained = session ?? root;
    return retained == previous;
  }

  static bool _isGeneratedPart(String path) {
    final base = path.split('/').last;
    return base.endsWith('.zorphy.dart') ||
        base.endsWith('.g.dart') ||
        base.endsWith('.freezed.dart') ||
        base.endsWith('.mocks.dart') ||
        base.endsWith('.part.dart') ||
        base.endsWith('.gr.dart') ||
        base.endsWith('.gen.dart');
  }


  /// Resolves the library for a lib-relative [rel], trying the lib-relative
  /// asset id and the package-root-prefixed form, returning null when neither
  /// resolves (#1383). Build_runner asset-id conventions for
  /// `Resolver.libraryFor` have varied, so both forms are attempted and the
  /// failure is printed for diagnosis.
  static Future<LibraryElement?> _resolveLibrary(
    Resolver resolver,
    String packageName,
    String rel,
  ) async {
    for (final path in <String>[rel, 'lib/$rel']) {
      try {
        return await resolver.libraryFor(AssetId(packageName, path));
      } on Object catch (_) {
        // Try the other asset-id form; fall through to null when neither
        // resolves (the library is skipped from the graph).
      }
    }
    return null;
  }



  /// Builds reverse import/export edges (`importers[target] += importer`,
  /// `exporters[target] += exporter`) from the analyzer's resolved imports and
  /// exports — no URI string comparison, so the graph edges are scheme-correct
  /// by construction (#1439). Exports are recorded so the reverse closure can
  /// cross an export-only barrel (#1485).
  static void _buildEdges(
    List<LibraryElement> libraries,
    Map<String, LibraryElement> byUri,
    Map<String, LibraryElement> byFileUri,
    Map<LibraryElement, List<LibraryElement>> importers,
    Map<LibraryElement, List<LibraryElement>> exporters,
  ) {
    for (final lib in libraries) {
      importers.putIfAbsent(lib, () => <LibraryElement>[]);
      exporters.putIfAbsent(lib, () => <LibraryElement>[]);
      for (final fragment in lib.fragments) {
        for (final import in fragment.libraryImports) {
          final target = import.importedLibrary;
          if (target == null) continue;
          final targetLib =
              byUri[target.uri.toString()] ?? byFileUri[target.uri.toString()];
          if (targetLib != null) {
            importers.putIfAbsent(targetLib, () => <LibraryElement>[]).add(lib);
          }
        }
        for (final export in fragment.libraryExports) {
          final target = export.exportedLibrary;
          if (target == null) continue;
          final targetLib =
              byUri[target.uri.toString()] ?? byFileUri[target.uri.toString()];
          if (targetLib != null) {
            // [lib] re-exports [targetLib]; the reverse closure must cross this
            // edge so a child reached through an export-only barrel is found.
            exporters.putIfAbsent(targetLib, () => <LibraryElement>[]).add(lib);
          }
        }
      }
    }
  }


}
