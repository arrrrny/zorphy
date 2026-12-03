/// Strips a v2 file's stale part directives for the v3 shared-part layout
/// (#249).
///
/// v3 emits its generated code as a colocated `<library>.zorphy.dart` part
/// (`shared_part_builder.dart`): the builder writes `part of
/// '<library>.dart';` inside the generated file but does NOT add a matching
/// `part` directive to the library — the directive is the consumer's to
/// declare (`project_validator.dart` treats `part '<library>.zorphy.dart';` as
/// the correct end state). A migrated file therefore KEEPS its
/// `part '<library>.zorphy.dart';` directive (named from
/// [PartDirectiveCleanArg.libraryFileName]); only a directive pointing at a
/// stale, differently-named file is dropped, and the correct name is
/// re-inserted in its place (#538). The v2 json_serializable
/// `part '<name>.g.dart';` belongs only to files that declare their own
/// `@JsonSerializable` classes.
///
/// [PartDirectiveCleaner.clean] keeps the correctly-named `.zorphy.dart`
/// directive (re-inserting it when every existing one was stale), and — when
/// [PartDirectiveCleanArg.stripJsonParts] is set — removes every `.g.dart`
/// directive, re-inserting exactly one clean `part '<name>.g.dart';` when the
/// library declares `@JsonSerializable` classes. The removed (stale)
/// `.zorphy.dart` URIs are reported so the CLI can delete the stale files
/// under `--apply`. Unparseable source is returned unchanged — never edit
/// blind.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

/// One source-span removal (`[start, end)` deleted from the source).
class _Removal {
  final int start;
  final int end;

  const _Removal(this.start, this.end);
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

  /// The clean `part '<name>.g.dart';` re-inserted for a file that declares
  /// its own `@JsonSerializable` classes; null when nothing was restored.
  final String? restoredJsonPart;

  /// The `part '<library>.zorphy.dart';` re-inserted when every existing
  /// zorphy part was stale (differently named); null when a correctly-named
  /// directive was kept or none existed (#538).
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
<<<<<<< HEAD
    : this(source, const <String>[], const <String>[], null, null);
=======
    : source = source,
      removedZorphyParts = const <String>[],
      removedJsonParts = const <String>[],
      restoredJsonPart = null;
>>>>>>> 723688f (test(mutation): row 48 — migrate cleaner suite to runtime tier, kill sweep survivors (specs/440))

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
  /// `part '<name>.g.dart';` when one must be restored. Without it the first
  /// removed `.g.dart` URI is reused.
  final String? libraryFileName;

  /// Whether the `.g.dart` directives may be stripped. The caller sets this
  /// only for files the codemod actually migrates (a v2 construct is
  /// present), so an unrelated json_serializable file passes through
  /// untouched.
  final bool stripJsonParts;

  const PartDirectiveCleanArg({
    required this.source,
    this.libraryFileName,
    this.stripJsonParts = false,
  });
}

/// The v2 part-directive cleaner (#249).
class PartDirectiveCleaner {
  const PartDirectiveCleaner._();

  /// Returns [source] with the stale part directives cleaned.
  ///
  /// A `part '<library>.zorphy.dart';` directive whose URI matches the
  /// library's own name (from [arg.libraryFileName]) is KEPT — v3 requires it
  /// (#538). A directive pointing at a stale, differently-named file is
  /// removed and the correct name re-inserted in its place; a file with no
  /// known library name keeps its zorphy directive untouched (never strip
  /// blind). `part '*.g.dart';` directives are removed only when
  /// [arg.stripJsonParts] is set; a file that declares its own
  /// `@JsonSerializable` classes then gets exactly one clean
  /// `part '<name>.g.dart';` back (named from [arg.libraryFileName]). An
  /// unparseable file is returned unchanged.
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
    for (final directive in unit.directives) {
      if (directive is! PartDirective) continue;
      final uri = directive.uri.stringValue;
      if (uri == null) continue;
      if (uri.endsWith('.zorphy.dart')) {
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
      } else if (arg.stripJsonParts && uri.endsWith('.g.dart')) {
        removals.add(
          _Removal(
            directive.offset,
            _pastTrailingNewline(source, directive.end),
          ),
        );
        jsonParts.add(uri);
      }
    }
    if (removals.isEmpty) return PartDirectiveCleanResult.unchanged(source);

    String? restored;
    if (arg.stripJsonParts &&
        jsonParts.isNotEmpty &&
        _declaresJsonSerializable(unit)) {
      restored = _cleanJsonUri(arg.libraryFileName, jsonParts);
    }
    // Every zorphy part was stale and none was kept: re-insert the correct
    // name so the migrated library still includes its generated part (#538).
    String? restoredZorphy;
    if (zorphyName != null &&
        zorphyParts.isNotEmpty &&
        keptZorphyPart == null) {
      restoredZorphy = zorphyName;
    }

    var result = source;
    final sorted = [...removals]..sort((a, b) => b.start.compareTo(a.start));
    for (final removal in sorted) {
      result = result.replaceRange(removal.start, removal.end, '');
    }
    final toInsert = <String>[
      if (restoredZorphy != null) "part '$restoredZorphy';",
      if (restored != null) "part '$restored';",
    ];
    if (toInsert.isNotEmpty) {
      final at = _insertionOffset(unit, removals);
      result = result.replaceRange(at, at, '\n${toInsert.join('\n')}');
    }
    return PartDirectiveCleanResult(
      result,
      zorphyParts,
      jsonParts,
      restored,
      restoredZorphy,
    );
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
    if (i < source.length && source.codeUnitAt(i) == cr) {
      i++;
      if (i < source.length && source.codeUnitAt(i) == lf) {
        i++;
      }
    } else if (i < source.length && source.codeUnitAt(i) == lf) {
      i++;
    }
    return i;
  }

  /// Whether any class in [unit] carries `@JsonSerializable` — such a file
  /// keeps a (clean) `.g.dart` part for its own DTOs.
  static bool _declaresJsonSerializable(CompilationUnit unit) {
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      for (final meta in declaration.metadata) {
        if (meta.name.name == 'JsonSerializable') return true;
      }
    }
    return false;
  }

  /// Strips a trailing `.dart` from [name], returning null when [name] is null
  /// or does not end in `.dart`. The shared guard behind both the zorphy and
  /// json part-name derivations, so the two stay in sync.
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
