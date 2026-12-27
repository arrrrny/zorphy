import 'dart:io';

import 'package:test/test.dart';

/// Acceptance gate for the query-predicates refactor (zorphy#1371): no
/// hand-written source under this package's `lib/` may exceed 600 LOC.
///
/// Generated parts (`*.g.dart`, `*.zorphy.dart`, …) are emitted output, not
/// hand-written sources, and are excluded — only hand-written files are
/// bounded. The guard fails red before the split of
/// `zorphy_query_predicates.dart` (674 LOC) and green after it is divided
/// into cohesive <=450-LOC part files.
void main() {
  test('no hand-written file under zorphy_annotation/lib/ exceeds 600 LOC', () {
    final lib = 'lib';
    final files = _handWrittenDartFiles(lib);
    expect(
      files,
      isNotEmpty,
      reason: 'expected hand-written sources under lib/',
    );

    final oversized = <String>[
      for (final f in files)
        if (_loc(f) > 600) '${_rel(f, lib)} (${_loc(f)} LOC)',
    ];
    expect(
      oversized,
      isEmpty,
      reason: 'hand-written sources over 600 LOC: ${oversized.join(', ')}',
    );
  });
}

/// Hand-written .dart files under [libPath], skipping generated output.
List<File> _handWrittenDartFiles(String libPath) {
  final root = Directory(libPath);
  if (!root.existsSync()) return const <File>[];
  final out = <File>[];
  _walk(root, out);
  return out;
}

void _walk(Directory dir, List<File> out) {
  for (final entity
      in dir.listSync()..sort((a, b) => a.path.compareTo(b.path))) {
    if (entity is Directory) {
      _walk(entity, out);
    } else if (entity is File && entity.path.endsWith('.dart')) {
      if (_isGenerated(entity.path)) continue;
      out.add(entity);
    }
  }
}

bool _isGenerated(String path) {
  return path.endsWith('.g.dart') ||
      path.endsWith('.zorphy.dart') ||
      path.endsWith('.zorphy2.dart') ||
      path.endsWith('.freezed.dart');
}

int _loc(File f) {
  final content = f.readAsStringSync();
  if (content.isEmpty) return 0;
  final lines = content.split('\n');
  // A trailing newline terminates the last line; don't count it as an extra
  // line — this matches `wc -l`.
  if (lines.last.isEmpty && content.endsWith('\n')) lines.removeLast();
  return lines.length;
}

String _rel(File f, String libPath) =>
    f.path.substring(libPath.length + 1); // strip leading "lib/"
