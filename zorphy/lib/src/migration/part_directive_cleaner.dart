/// Manages a library's part directives for the v3 shared-part layout
/// (#249, #538, #1019).
///
/// v3 emits its generated code as a colocated `<library>.zorphy.dart` part
/// (`shared_part_builder.dart`): the builder writes `part of`
/// `'<library>.dart';` inside the generated file but does NOT add a matching
/// `part` directive to the library — the directive is the consumer's to
/// declare (`project_validator.dart` treats `part '<library>.zorphy.dart';` as
/// the correct end state). A migrated file therefore keeps (or gains) exactly
/// one `part '<library>.zorphy.dart';`; a directive pointing at a stale,
/// differently-named file is replaced with the correct name (#538).
///
/// `.g.dart` is NOT a Zorphy output (arrrrny/zorphy#1019): it belongs to
/// source_gen's combining builder and the generators behind it
/// (json_serializable, riverpod, freezed, realm, …). [clean] inspects the
/// file's AST and only touches a `.g.dart` directive when the file declares a
/// Zorphy archetype AND has no `.zorphy.dart` directive yet (Trap 11):
///
///  - no other codegen annotation in the file -> the `.g.dart` directive is
///    REWRITTEN to the `.zorphy.dart` one (Zorphy owned that part);
///  - another codegen annotation present (`@JsonSerializable`, `@riverpod`,
///    `@freezed`, `@RealmModel`) -> `.zorphy.dart` is INSERTED beside the kept
///    `.g.dart`, so both generators keep their output (arrrrny/zuraffa#2433).
///
/// A file with no Zorphy archetype keeps every `.g.dart` directive untouched.
/// Unparseable source is returned unchanged — never edit blind.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// The Zorphy archetype annotations that make a library a Zorphy library: the
/// v2 spellings a migrated tree may still carry plus the v3 zero-preset set.
/// `V3Codemod.archetypeAnnotations` derives from this same set, so the
/// cleaner and the codemod cannot drift apart (arrrrny/zorphy#1031).
const zorphyArchetypeAnnotations = <String>{
  'Zorphy',
  'Zorphy2',
  'ZorphySealed',
  'ZorphyEntity',
  'ZorphyValue',
  'ZorphyUnion',
  'ZorphyState',
  'ZorphyIntent',
};

/// Annotations that make ANOTHER generator claim the library's `.g.dart`
/// (source_gen's combining builder combines their outputs into it). Both the
/// lower-case and capitalized spellings of the ones that vary are listed.
const _nonZorphyCodegenAnnotations = <String>{
  'JsonSerializable',
  'riverpod',
  'Riverpod',
  'freezed',
  'Freezed',
  'RealmModel',
};

/// One source-span removal (`[start, end)` deleted from the source).
class _Removal {
  final int start;
  final int end;

  const _Removal(this.start, this.end);
}

/// The annotations a compilation unit declares anywhere in its tree.
class _DeclaredAnnotations extends RecursiveAstVisitor<void> {
  final zorphy = <String>{};
  final otherCodegen = <String>{};

  @override
  void visitAnnotation(Annotation node) {
    // The last segment names the annotation, so a prefixed spelling
    // (`@z.ZorphyEntity`) is recognized (issue #1460).
    final name = node.name.name.split('.').last;
    if (zorphyArchetypeAnnotations.contains(name)) zorphy.add(name);
    if (_nonZorphyCodegenAnnotations.contains(name)) otherCodegen.add(name);
  }
}

/// The outcome of cleaning one source file.
class PartDirectiveCleanResult {
  /// The source with the stale directives removed (and the clean json part
  /// re-inserted, when applicable).
  final String source;

  /// URIs of the removed (stale, differently-named) `part '*.zorphy.dart';`
  /// directives — the stale 2.x files the CLI deletes under `--apply`. A
  /// correctly-named directive is kept and never appears here (#538).
  final List<String> removedZorphyParts;

  /// URIs of the removed `part '*.g.dart';` directives.
  final List<String> removedJsonParts;

  /// The clean `part '<name>.g.dart';` re-inserted for a file that keeps a
  /// non-Zorphy codegen annotation; null when nothing was restored.
  final String? restoredJsonPart;

  /// The `part '<library>.zorphy.dart';` re-inserted when every existing
  /// zorphy part was stale (differently named), or inserted beside a kept
  /// `.g.dart`; null when a correctly-named directive was kept or none
  /// existed (#538).
  final String? restoredZorphyPart;

  const PartDirectiveCleanResult(
    this.source,
    this.removedZorphyParts,
    this.removedJsonParts,
    this.restoredJsonPart,
    this.restoredZorphyPart,
  );

  /// A result that leaves [source] byte-for-byte unchanged.
  const PartDirectiveCleanResult.unchanged(String source)
    : this(source, const <String>[], const <String>[], null, null);

  /// Whether the cleaning touched the source at all.
  bool get changed =>
      removedZorphyParts.isNotEmpty ||
      removedJsonParts.isNotEmpty ||
      restoredJsonPart != null ||
      restoredZorphyPart != null;
}

/// The arguments of [PartDirectiveCleaner.clean].
class PartDirectiveCleanArg {
  /// The source of the library file being cleaned.
  final String source;

  /// The library file's own name (`user.dart`), used to name the clean
  /// `part '<name>.zorphy.dart';` / `part '<name>.g.dart';` when one must be
  /// restored. Without it the first removed URI is reused for its extension.
  final String? libraryFileName;

  const PartDirectiveCleanArg({required this.source, this.libraryFileName});
}

/// The v2 part-directive cleaner (#249, #538, #1019).
class PartDirectiveCleaner {
  const PartDirectiveCleaner._();

  /// Returns [source] with the stale part directives cleaned.
  ///
  /// A `part '<library>.zorphy.dart';` directive whose URI matches the
  /// library's own name (from [arg.libraryFileName]) is KEPT. A directive
  /// pointing at a stale, differently-named file is removed and the correct
  /// name re-inserted in its place; a file with no known library name keeps
  /// its zorphy directive untouched (never strip blind).
  ///
  /// `.g.dart` directives are handled per the AST rule in this library's doc
  /// comment: untouched without a Zorphy archetype or with an existing
  /// `.zorphy.dart` part, rewritten for a pure-Zorphy file, and kept (one
  /// clean directive) beside an inserted `.zorphy.dart` when another codegen
  /// annotation owns it. An unparseable file is returned unchanged.
  static PartDirectiveCleanResult clean(PartDirectiveCleanArg arg) {
    final source = arg.source;
    CompilationUnit unit;
    try {
      unit = parseString(content: source).unit;
    } on ArgumentError {
      return PartDirectiveCleanResult.unchanged(source);
    }

    final zorphyName = _zorphyUri(arg.libraryFileName);
    final removals = <_Removal>[];
    final zorphyParts = <String>[];
    final jsonParts = <String>[];
    String? keptZorphyPart;
    var declaredZorphyPart = false;
    for (final directive in unit.directives) {
      if (directive is! PartDirective) continue;
      final uri = directive.uri.stringValue;
      if (uri == null) continue;
      if (uri.endsWith('.zorphy.dart')) {
        declaredZorphyPart = true;
        if (zorphyName != null && uri == zorphyName) {
          keptZorphyPart = uri;
        } else if (zorphyName != null) {
          removals.add(
            _Removal(
              directive.offset,
              _pastTrailingNewline(source, directive.end),
            ),
          );
          zorphyParts.add(uri);
        }
        // No known library name: keep the directive — never strip blindly.
      } else if (uri.endsWith('.g.dart')) {
        jsonParts.add(uri);
        // The removal itself is decided below, once the AST is known.
      }
    }

    final annotations = _declaredAnnotations(unit);
    // Every `.zorphy.dart` directive sets `declaredZorphyPart`, so the
    // declared flag is the whole "this file has a zorphy part" answer.
    final hasZorphyPart = declaredZorphyPart;
    final zorphyTarget =
        zorphyName ?? _zorphyUriFromJsonPart(jsonParts.firstOrNull);
    final ownsJsonPart =
        annotations.zorphy.isNotEmpty &&
        !hasZorphyPart &&
        zorphyTarget != null &&
        jsonParts.isNotEmpty;
    final hasOtherCodegen = annotations.otherCodegen.isNotEmpty;

    String? restoredJson;
    if (ownsJsonPart && hasOtherCodegen) {
      restoredJson = _cleanJsonUri(arg.libraryFileName, jsonParts);
    }

    if (ownsJsonPart) {
      for (final directive in unit.directives) {
        if (directive is! PartDirective) continue;
        final uri = directive.uri.stringValue;
        if (uri == null || !uri.endsWith('.g.dart')) continue;
        removals.add(
          _Removal(
            directive.offset,
            _pastTrailingNewline(source, directive.end),
          ),
        );
      }
    } else {
      // Not ours to touch: report nothing and remove nothing.
      jsonParts.clear();
    }

    String? restoredZorphy;
    if (keptZorphyPart == null) {
      if (zorphyParts.isNotEmpty) {
        // Every zorphy part was stale and none was kept: re-insert the correct
        // name so the migrated library still includes its generated part
        // (#538). `zorphyParts` is only filled when the name is known, so
        // `zorphyName` is non-null here.
        restoredZorphy = zorphyName;
      } else if (ownsJsonPart) {
        restoredZorphy = zorphyTarget;
      }
    }

    if (removals.isEmpty) return PartDirectiveCleanResult.unchanged(source);

    var result = source;
    final sorted = [...removals]..sort((a, b) => b.start.compareTo(a.start));
    for (final removal in sorted) {
      result = result.replaceRange(removal.start, removal.end, '');
    }
    final toInsert = <String>[
      if (restoredZorphy != null) "part '$restoredZorphy';",
      if (restoredJson != null) "part '$restoredJson';",
    ];
    if (toInsert.isNotEmpty) {
      final at = _insertionOffset(unit, removals);
      result = result.replaceRange(at, at, '\n${toInsert.join('\n')}');
    }
    return PartDirectiveCleanResult(
      result,
      zorphyParts,
      jsonParts,
      restoredJson,
      restoredZorphy,
    );
  }

  /// The declared annotations of [unit].
  static _DeclaredAnnotations _declaredAnnotations(CompilationUnit unit) {
    final collector = _DeclaredAnnotations();
    unit.accept(collector);
    return collector;
  }

  /// A `PartDirective`'s `end` is its `;`, not the end of the line. Consume the
  /// trailing newline (LF or CRLF, when present) so removing a directive does
  /// not leave a stray blank line in the migrated source — the tool does not
  /// `dart format` its own output (#257 review). A directive followed by
  /// anything else (a trailing comment, another directive on the same line,
  /// or end of file) is left exactly as-is.
  static int _pastTrailingNewline(String source, int end) {
    const cr = 0x0D;
    const lf = 0x0A;
    var i = end;
    if (i < source.length && source.codeUnitAt(i) == cr) i++;
    if (i < source.length && source.codeUnitAt(i) == lf) i++;
    return i;
  }

  /// Strips a trailing `.dart` from [name], returning null when [name] is null
  /// or does not end in `.dart`. The shared guard behind the zorphy and json
  /// part-name derivations, so the two stay in sync.
  static String? _stripDartSuffix(String? name) =>
      name != null && name.endsWith('.dart')
      ? name.substring(0, name.length - '.dart'.length)
      : null;

  /// The URI of the kept/re-inserted zorphy part: named after the library
  /// file (`user.dart` -> `user.zorphy.dart`), or null when the library name
  /// is unknown (the directive is then left untouched).
  static String? _zorphyUri(String? libraryFileName) {
    final base = _stripDartSuffix(libraryFileName);
    return base == null ? null : '$base.zorphy.dart';
  }

  /// The zorphy URI derived from an existing `.g.dart` part when the library
  /// file name is unknown (`legacy.g.dart` -> `legacy.zorphy.dart`).
  static String? _zorphyUriFromJsonPart(String? jsonPart) {
    if (jsonPart == null || !jsonPart.endsWith('.g.dart')) return null;
    return '${jsonPart.substring(0, jsonPart.length - '.g.dart'.length)}'
        '.zorphy.dart';
  }

  /// The URI of the restored json part: named after the library file when
  /// known, else the first URI that was removed (dedupe with an unknown
  /// library name).
  static String? _cleanJsonUri(
    String? libraryFileName,
    List<String> removedJsonParts,
  ) {
    final base = _stripDartSuffix(libraryFileName);
    if (base != null) return '$base.g.dart';
    return removedJsonParts.isEmpty ? null : removedJsonParts.first;
  }

  /// The offset (in the ALREADY-REMOVED result) where the restored directive
  /// belongs: right after the last directive that survived the cleaning, so
  /// it stays inside the directive region.
  static int _insertionOffset(CompilationUnit unit, List<_Removal> removals) {
    Directive? lastKept;
    for (final directive in unit.directives) {
      final removed = removals.any(
        (removal) => removal.start == directive.offset,
      );
      if (!removed) lastKept = directive;
    }
    int shiftBefore(int offset) {
      var shift = 0;
      for (final removal in removals) {
        if (removal.start < offset) shift += removal.end - removal.start;
      }
      return offset - shift;
    }

    if (lastKept != null) return shiftBefore(lastKept.end);
    // Every directive was removed: restore where the first one started.
    final first = removals.reduce((a, b) => a.start < b.start ? a : b);
    return shiftBefore(first.start);
  }
}
