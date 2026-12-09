import 'dart:io';

import 'package:test/test.dart';

/// The tracked `zorphy/pubspec_overrides.yaml` must survive a CI pin (issue
/// #837).
///
/// The pin it carried when #837 was filed was a temporary git ref for
/// `zuraffa_mutation_gate 0.7.0`, which pub.dev's daily publish limit had
/// blocked; 0.8.0 is on the registry now, so that entry is gone and the file
/// carries only its dev-only path override. The regression, not the pin, is what
/// this test protects: every CI job that needed a local path or a different
/// `analyzer` rewrote the whole file with `>`, which dropped the tracked entry,
/// and the next `dart pub get` failed with "doesn't match any versions" — so
/// `analyze`, `test` and `analyzer_compat` went red on every pull request while
/// `mutation_gate_shards` stayed green, a red CI that names no defect in the
/// change under test. `scripts/ci_overrides.py` merges instead of replacing, and
/// the last test here stops a new call site from re-introducing `>`.

/// The repository root: this test runs with the `zorphy` package as cwd.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

final String _script = '$_repoRoot/scripts/ci_overrides.py';

/// A git-ref pin, as one would look when the gate is temporarily unreleased.
/// Only the shape matters now: no tracked file carries one.
const String _gateRef = '4c01de0cca4d02ab5b09281ff25c8fc4a8cce30e';

/// The entry the tracked file really carries: the dev-only sibling path.
const String _trackedPathPin = 'path: ../zorphy_annotation';

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('ci_overrides_'));
  tearDown(() => temp.deleteSync(recursive: true));

  String merge(String target, String entries) {
    final input = File('${temp.path}/entries.yaml')..writeAsStringSync(entries);
    final result = Process.runSync('bash', [
      '-c',
      'python3 \'$_script\' \'$target\' < \'${input.path}\'',
    ]);
    expect(
      result.exitCode,
      0,
      reason: 'ci_overrides.py failed:\n${result.stdout}\n${result.stderr}',
    );
    return File(target).readAsStringSync();
  }

  group('ci_overrides.py merges instead of replacing', () {
    test(
      'a pin keeps the tracked offline-gate override (the #837 regression)',
      () {
        final target = File('${temp.path}/pubspec_overrides.yaml')
          ..writeAsStringSync(
            File('$_repoRoot/zorphy/pubspec_overrides.yaml').readAsStringSync(),
          );
        expect(
          target.readAsStringSync(),
          contains(_trackedPathPin),
          reason: 'the tracked file is the fixture this test protects',
        );

        final merged = merge(
          target.path,
          'zorphy_annotation:\n  path: ../zorphy_annotation\n'
          'analyzer: ^14.0.0\n'
          'json_serializable:\n  git:\n'
          '    url: https://github.com/google/json_serializable.dart\n'
          '    path: json_serializable\n',
        );

        expect(merged, contains(_trackedPathPin));
        expect(merged, contains('analyzer: ^14.0.0'));
        expect(
          merged,
          contains('url: https://github.com/google/json_serializable.dart'),
        );
        expect(merged.trimRight().split('\n').first, 'dependency_overrides:');
      },
    );

    test('replacing an entry leaves its siblings and their comments alone', () {
      final target = File('${temp.path}/pubspec_overrides.yaml')
        ..writeAsStringSync(
          'dependency_overrides:\n'
          '  # Why the gate is pinned.\n'
          '  zuraffa_mutation_gate:\n'
          '    git:\n'
          '      url: https://github.com/arrrrny/zuraffa_mutation_gate.git\n'
          '      ref: $_gateRef\n'
          '  zorphy_annotation:\n'
          '    path: ../zorphy_annotation\n',
        );

      final merged = merge(
        target.path,
        'zorphy_annotation:\n  path: /elsewhere\n',
      );

      expect(merged, contains('path: /elsewhere'));
      expect(merged, isNot(contains('path: ../zorphy_annotation')));
      expect(merged, contains(_gateRef));
      expect(merged, contains('# Why the gate is pinned.'));
    });

    test('a missing file is created with the header and the entries', () {
      final target = '${temp.path}/missing.yaml';
      final merged = merge(target, 'analyzer: ^13.0.0\n');
      expect(merged, 'dependency_overrides:\n  analyzer: ^13.0.0\n');
    });

    test('merging the same entries twice is byte-identical', () {
      final target = File('${temp.path}/pubspec_overrides.yaml')
        ..writeAsStringSync(
          File('$_repoRoot/zorphy/pubspec_overrides.yaml').readAsStringSync(),
        );
      final entries = 'analyzer: ^14.0.0\n';
      final once = merge(target.path, entries);
      final twice = merge(target.path, entries);
      expect(twice, once);
    });

    test('no workflow rewrites a tracked pubspec_overrides.yaml with `>`', () {
      // The regression is not only in the file this test protects: the next job
      // that needs a pin will reach for the same one-liner. Grep every workflow
      // for it, so adding one is a test failure instead of a red CI nobody can
      // attribute.
      final offenders = _workflowLines(
        (String line) =>
            line.contains('pubspec_overrides.yaml') &&
            RegExp(r'(^|\s|")>\s*\S*pubspec_overrides\.yaml').hasMatch(line),
      );
      expect(
        offenders,
        isEmpty,
        reason:
            'these steps replace the tracked overrides file and drop its '
            'zuraffa_mutation_gate pin — merge with scripts/ci_overrides.py '
            'instead:\n${offenders.join('\n')}',
      );
    });

    test('no workflow feeds the merge through a heredoc', () {
      // A heredoc terminator does not survive `run: |`: GitHub de-indents the
      // block by its common indentation, so an `EOF` under an `if` arrives as
      // `  EOF`, and bash reads to end of file looking for it —
      // `syntax error: unexpected end of file from `if' command`. The entries
      // go in through a pipeline of quoted `printf` arguments, where the
      // leading spaces live inside the quotes.
      final offenders = _workflowLines(
        (String line) =>
            line.contains('ci_overrides.py') && line.contains('<<'),
      );
      expect(
        offenders,
        isEmpty,
        reason:
            'a heredoc terminator cannot survive `run: |` re-indentation; pipe '
            'the entries in with `printf` instead:\n${offenders.join('\n')}',
      );
    });
  });
}

/// Every line of every workflow that [matches], prefixed with its file name.
List<String> _workflowLines(bool Function(String line) matches) {
  final workflows = Directory('$_repoRoot/.github/workflows')
      .listSync()
      .whereType<File>()
      .where(
        (File file) =>
            file.path.endsWith('.yaml') || file.path.endsWith('.yml'),
      )
      .toList(growable: false);
  expect(workflows, isNotEmpty, reason: 'no workflows found');

  return <String>[
    for (final workflow in workflows)
      for (final line in workflow.readAsLinesSync())
        if (matches(line)) '${workflow.uri.pathSegments.last}: $line',
  ];
}
