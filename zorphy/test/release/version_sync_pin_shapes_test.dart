import 'dart:io';

import 'package:test/test.dart';

/// The zorphy_annotation pin has exactly two admissible shapes, and
/// `scripts/check_version_sync.sh` has to accept BOTH (issue #1104).
///
/// The release of 3.9.0 failed its own publish gate because two guards held
/// halves of the same invariant and disagreed about the window between a
/// version bump and the upload:
///
///   * `check_internal_constraints.sh` demanded the committed pin still ADMIT
///     the previously published release, so the release commit had to carry
///     `^<previous>` (issue #1226 later tightened it to name the release);
///   * `check_version_sync.sh` demanded the committed pin equal
///     `^<current version>`, so the same commit had to carry `^<current>`.
///
/// No single tree satisfied both, so the release was unbuildable without hand
/// editing. The post-publish shape is `^<current>`; the pre-publish shape is
/// `^<previously published>`, read from the same `annotation-v*` tags the other
/// guard uses so the two cannot disagree about what "previously published"
/// means. A pin two releases stale stays rejected — the widening is one
/// release wide, not a blanket acceptance.
///
/// Each case writes a synthetic release tree into a temp directory, copies the
/// real script in, and asserts its verdict, so CI and this test exercise the
/// same code path.
void main() {
  final repoRoot = Directory('${Directory.current.path}/..')
      .resolveSymbolicLinksSync();
  final script = File('$repoRoot/scripts/check_version_sync.sh');
  late Directory temp;

  /// Writes a synthetic release tree and runs the real script inside it.
  ///
  /// [tags] are created on an empty commit, which is what makes the script's
  /// `git tag --list` read a published release.
  ProcessResult run({
    required String version,
    required String pin,
    String migratorPin = '',
    String? annotationVersion,
    List<String> tags = const <String>[],
  }) {
    temp = Directory.systemTemp.createTempSync('zorphy-version-sync-');

    // A path dependency is block form, which is what the script's awk reads.
    final dependency = pin == 'path'
        ? '  zorphy_annotation:\n    path: ../zorphy_annotation\n'
        : '  zorphy_annotation: $pin\n';

    String pubspec(String name, String ver) {
      return 'name: $name\n'
          'version: $ver\n'
          '\n'
          'dependencies:\n'
          '$dependency';
    }

    void write(String path, String contents) {
      File('${temp.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(contents);
    }

    write('zorphy/pubspec.yaml', pubspec('zorphy', version));
    write(
      'zorphy_annotation/pubspec.yaml',
      'name: zorphy_annotation\nversion: ${annotationVersion ?? version}\n',
    );
    write(
      'zorphy_migrator/pubspec.yaml',
      migratorPin.isEmpty
          ? pubspec('zorphy_migrator', version)
          : 'name: zorphy_migrator\nversion: $version\n\n'
                'dependencies:\n  zorphy_annotation: $migratorPin\n',
    );
    write('scripts/check_version_sync.sh', script.readAsStringSync());

    void git(List<String> args) {
      final result = Process.runSync('git', <String>[
        '-c',
        'user.name=test',
        '-c',
        'user.email=test@example.com',
        ...args,
      ], workingDirectory: temp.path);
      expect(
        result.exitCode,
        0,
        reason: 'git ${args.join(' ')}: ${result.stderr}',
      );
    }

    git(<String>['init', '-q']);
    git(<String>['commit', '-q', '--allow-empty', '-m', 'init']);
    for (final tag in tags) {
      git(<String>['tag', tag]);
    }

    return Process.runSync('bash', <String>[
      'scripts/check_version_sync.sh',
    ], workingDirectory: temp.path);
  }

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  test('accepts the post-publish pin: the version being released', () {
    final result = run(
      version: '3.9.1',
      pin: '^3.9.1',
      tags: const <String>['annotation-v3.9.1'],
    );

    expect(result.exitCode, 0, reason: result.stdout.toString());
    expect(result.stdout, contains('all 3 packages at version 3.9.1'));
  });

  test('accepts the pre-publish pin: the previously published release', () {
    // The 3.9.0 failure verbatim: version bumped, pin still on the release that
    // is actually on the registry, which is the only tree the pre-publish gate
    // can resolve against.
    final result = run(
      version: '3.9.2',
      pin: '^3.9.1',
      tags: const <String>['annotation-v3.9.1'],
    );

    expect(result.exitCode, 0, reason: result.stdout.toString());
  });

  test('rejects a pin two releases stale', () {
    final result = run(
      version: '3.9.2',
      pin: '^3.9.0',
      tags: const <String>['annotation-v3.9.1'],
    );

    expect(result.exitCode, 1);
    expect(
      result.stdout,
      contains('must depend on zorphy_annotation: ^3.9.2 or ^3.9.1'),
      reason: 'the rejection must name both admissible pins',
    );
  });

  test('rejects the previous pin once the current version is published', () {
    // Post-publish the tag for the current version exists, so "previously
    // published" IS the current version and the older pin is no longer
    // admissible: the widening is exactly one release wide.
    final result = run(
      version: '3.9.1',
      pin: '^3.9.0',
      tags: const <String>['annotation-v3.9.1'],
    );

    expect(result.exitCode, 1);
    expect(result.stdout, contains('^3.9.1'));
  });

  test('accepts a path pin, which is local development', () {
    final result = run(
      version: '3.9.1',
      pin: 'path',
      tags: const <String>['annotation-v3.9.1'],
    );

    expect(result.exitCode, 0, reason: result.stdout.toString());
  });

  test('rejects diverged versions before judging any pin', () {
    final result = run(
      version: '3.9.1',
      pin: '^3.9.1',
      annotationVersion: '3.9.0',
      tags: const <String>['annotation-v3.9.1'],
    );

    expect(result.exitCode, 1);
    expect(result.stdout, contains('version mismatch'));
  });

  test('rejects a stale pin on the migrator package too', () {
    final result = run(
      version: '3.9.2',
      pin: '^3.9.1',
      migratorPin: '^3.8.5',
      tags: const <String>['annotation-v3.9.1'],
    );

    expect(result.exitCode, 1);
    expect(result.stdout, contains('zorphy_migrator/pubspec.yaml'));
  });
}
