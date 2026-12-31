import 'model.dart';

/// Applies source-span replacements and produces unified diffs.
///
/// Only annotated class spans are replaced — file order, comments, and
/// unrelated code are preserved by construction (spans applied in reverse
/// offset order over the original source).
class Rewriter {
  /// Applies [replacements] (spanEnd-exclusive) to [source].
  ///
  /// Overlaps are guarded: a replacement that overlaps an earlier (lower
  /// offset) one would be applied against stale offsets and corrupt the
  /// file, so it is dropped (detection shouldn't produce overlaps — this is
  /// the guard that keeps a bad detection from silently corrupting the
  /// source rather than applying a wrong span).
  String applySpans(String source, List<SpanReplacement> replacements) {
    final sorted = [..._dropOverlapping(replacements)]
      ..sort((a, b) => b.start.compareTo(a.start)); // reverse offset order
    var result = source;
    for (final r in sorted) {
      result = result.replaceRange(r.start, r.end, r.replacement);
    }
    return result;
  }

  /// Drops replacements overlapping an earlier (lower-offset) one, keeping
  /// the earliest span. Returns the kept spans in ascending offset order.
  List<SpanReplacement> _dropOverlapping(List<SpanReplacement> replacements) {
    final sorted = [...replacements]
      ..sort((a, b) => a.start.compareTo(b.start));
    final kept = <SpanReplacement>[];
    for (final r in sorted) {
      if (kept.isNotEmpty && r.start < kept.last.end) continue; // overlaps
      kept.add(r);
    }
    return kept;
  }

  /// Rewrites the file-level directives a migration implies:
  /// `package:freezed_annotation/...` → `package:zorphy_annotation/...` and
  /// a `.freezed.dart` part → the matching `.zorphy.dart` part (issue #1459:
  /// the migrator never rewrote these, so the output kept importing freezed
  /// and pointing at the v2 part while using zorphy annotations).
  String rewriteImportsAndParts(String source) {
    var result = source.replaceAll(
      'package:freezed_annotation/freezed_annotation.dart',
      'package:zorphy_annotation/zorphy_annotation.dart',
    );
    // part 'x.freezed.dart' / part 'x.freezed.g.dart' → 'x.zorphy.dart'.
    result = result.replaceAllMapped(
      RegExp(r"part\s+'([^']*)\.freezed(?:\.g)?\.dart'"),
      (m) => "part '${m.group(1)}.zorphy.dart'",
    );
    return result;
  }

  /// The full per-file revision: class-span replacements, then the
  /// import/part rewrite (issue #1459), then the `json_annotation` import
  /// a preserved `@JsonKey` needs. With no replacements the source is
  /// returned byte-identical (report-only files stay untouched).
  String revise(String source, List<SpanReplacement> replacements) {
    if (replacements.isEmpty) return source;
    return ensureJsonAnnotationImport(
      rewriteImportsAndParts(applySpans(source, replacements)),
    );
  }

  /// The explicit `json_annotation` import a migrated library needs once it
  /// keeps a `@JsonKey`.
  static const jsonAnnotationImport =
      "import 'package:json_annotation/json_annotation.dart';";

  /// Adds [jsonAnnotationImport] to [source] when it still carries a
  /// `@JsonKey` and does not import it yet.
  ///
  /// Layer 0 (`zorphy_annotation`) stopped depending on and re-exporting
  /// `json_annotation` in 3.9.0 (#1027). The migrator preserves a source
  /// `@JsonKey(...)` verbatim and turns `@Default(expr)` into
  /// `@JsonKey(defaultValue: expr)`, so a migrated library that keeps either
  /// would no longer resolve the annotation through the zorphy import. The
  /// import is inserted after the last existing import; a `part of` file
  /// shares its library's imports and gets no directive of its own.
  String ensureJsonAnnotationImport(String source) {
    if (!source.contains('@JsonKey')) return source;
    if (source.contains('json_annotation/json_annotation.dart')) return source;
    if (RegExp(r'^\s*part of\s', multiLine: true).hasMatch(source)) {
      return source;
    }
    final imports = RegExp(
      r'^import\s+.*;$',
      multiLine: true,
    ).allMatches(source).toList();
    if (imports.isEmpty) return source;
    final at = imports.last.end;
    return source.replaceRange(at, at, '\n$jsonAnnotationImport');
  }

  /// Produces a unified diff between [original] and [revised]
  /// (LCS-based, 3 lines of context).
  String unifiedDiff(String original, String revised, String path) {
    final a = original.split('\n');
    final b = revised.split('\n');
    final hunks = _hunks(a, b);
    if (hunks.isEmpty) return '';

    final sb = StringBuffer()
      ..writeln('--- a/$path')
      ..writeln('+++ b/$path');
    for (final hunk in hunks) {
      sb.write(hunk);
    }
    return sb.toString();
  }

  List<String> _hunks(List<String> a, List<String> b) {
    // Trim the common leading/trailing lines so the LCS table scales with
    // the changed hunk, not the whole document (#1594). The trimmed lines are
    // common matches, spliced back below with their original line numbers.
    var prefix = 0;
    final prefixMax = a.length < b.length ? a.length : b.length;
    while (prefix < prefixMax && a[prefix] == b[prefix]) {
      prefix++;
    }
    var suffix = 0;
    final suffixMax = a.length - prefix < b.length - prefix
        ? a.length - prefix
        : b.length - prefix;
    while (suffix < suffixMax &&
        a[a.length - 1 - suffix] == b[b.length - 1 - suffix]) {
      suffix++;
    }
    final ma = a.sublist(prefix, a.length - suffix);
    final mb = b.sublist(prefix, b.length - suffix);

    final table = _lcsTable(ma, mb);
    final ops = <_DiffOp>[];
    var i = 0, j = 0;
    while (i < ma.length && j < mb.length) {
      if (ma[i] == mb[j]) {
        ops.add(_DiffOp(' ', ma[i], i + prefix + 1, j + prefix + 1));
        i++;
        j++;
      } else if (table[i + 1][j] >= table[i][j + 1]) {
        ops.add(_DiffOp('-', ma[i], i + prefix + 1, null));
        i++;
      } else {
        ops.add(_DiffOp('+', mb[j], null, j + prefix + 1));
        j++;
      }
    }
    while (i < ma.length) {
      ops.add(_DiffOp('-', ma[i], i + prefix + 1, null));
      i++;
    }
    while (j < mb.length) {
      ops.add(_DiffOp('+', mb[j], null, j + prefix + 1));
      j++;
    }
    // Splice the trimmed common lines back as matches, original line numbers.
    ops.insertAll(0, [
      for (var k = 0; k < prefix; k++) _DiffOp(' ', a[k], k + 1, k + 1),
    ]);
    ops.addAll([
      for (var k = 0; k < suffix; k++)
        _DiffOp(
          ' ',
          a[a.length - suffix + k],
          a.length - suffix + k + 1,
          b.length - suffix + k + 1,
        ),
    ]);

    // Group into hunks with 3 lines of context.
    const context = 3;
    final hunks = <String>[];
    var idx = 0;
    while (idx < ops.length) {
      // Find next change.
      var changeIdx = idx;
      while (changeIdx < ops.length && ops[changeIdx].tag == ' ') {
        changeIdx++;
      }
      if (changeIdx == ops.length) break;

      final start = (changeIdx - context) > idx ? changeIdx - context : idx;
      var end = changeIdx;
      var lastChange = changeIdx;
      while (end < ops.length) {
        if (ops[end].tag != ' ') {
          lastChange = end;
        } else if (end - lastChange > 2 * context) {
          break;
        }
        end++;
      }
      final stop = (lastChange + context + 1) < end
          ? lastChange + context + 1
          : end;

      final slice = ops.sublist(start, stop);
      final oldStart = slice.firstWhere(
        (o) => o.oldLine != null,
        orElse: () => slice.first,
      );
      final newStart = slice.firstWhere(
        (o) => o.newLine != null,
        orElse: () => slice.first,
      );
      final oldCount = slice.where((o) => o.tag != '+').length;
      final newCount = slice.where((o) => o.tag != '-').length;

      final sb = StringBuffer()
        ..writeln(
          '@@ -${oldStart.oldLine ?? 1},$oldCount '
          '+${newStart.newLine ?? 1},$newCount @@',
        );
      for (final op in slice) {
        sb.writeln('${op.tag}${op.text}');
      }
      hunks.add(sb.toString());
      idx = stop;
    }
    return hunks;
  }

  List<List<int>> _lcsTable(List<String> a, List<String> b) {
    final table = List.generate(
      a.length + 1,
      (_) => List<int>.filled(b.length + 1, 0),
    );
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        table[i][j] = a[i] == b[j]
            ? table[i + 1][j + 1] + 1
            : (table[i + 1][j] > table[i][j + 1]
                  ? table[i + 1][j]
                  : table[i][j + 1]);
      }
    }
    return table;
  }
}

/// A single span replacement over the original source.
class SpanReplacement {
  final int start;
  final int end;
  final String replacement;

  const SpanReplacement(this.start, this.end, this.replacement);
}

class _DiffOp {
  final String tag; // ' ', '-', '+'
  final String text;
  final int? oldLine;
  final int? newLine;

  _DiffOp(this.tag, this.text, this.oldLine, this.newLine);
}

/// Builds the list of span replacements for a file's detected models.
List<SpanReplacement> replacementsFor(
  List<FreezedClassModel> models,
  String Function(FreezedClassModel) render,
) {
  return [
    for (final m in models.where((m) => m.isMigratable))
      SpanReplacement(m.spanStart, m.spanEnd, render(m)),
  ];
}
