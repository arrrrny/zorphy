import 'dart:io';

import 'package:test/test.dart';

/// Regression gate for issue #358: a release must not be able to SILENTLY
/// delete an internal `lib/src/` module.
///
/// `3.0.0-dev.6` ("enterprise remediation + hygiene") dropped
/// `zorphy/lib/src/merge/` with no changelog callout and no deprecation window.
/// The module was never a public `zorphy.dart` export, so consumers reaching it
/// via `implementation_imports` (e.g. zuraffa's `smart_merge_writer.dart`,
/// which imports `MergeMode`/`MergeOrchestrator`) broke at compile time on a
/// routine constraint bump. Nothing in the release flow diffed the emitted
/// `lib/src` tree against the previous tag, so the deletion rode along unseen.
///
/// These tests pin a tree-diff guard into the release flow: it fails when a
/// file under any package's `lib/src/` is deleted relative to the previous
/// release tag, and `publish.sh` runs it in the pre-publish gate.

/// The repository root: this test runs with the `zorphy` package as cwd (the
/// documented `dart test` invocation) and the package sits directly under it.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

String _read(String relative) =>
    File('$_repoRoot/$relative').readAsStringSync();

void main() {
  group('lib/src tree-diff release guard (issue #358)', () {
    late Directory root;

    /// A throwaway git repo carrying the guard script under `scripts/`, with
    /// two commits: [previous] tagged as a release, then a deletion commit on
    /// top. The script resolves the repo root from its own location, so the
    /// layout mirrors the real checkout.
    Future<void> initRepo() async {
      void git(List<String> args) {
        final r = Process.runSync('git', args, workingDirectory: root.path);
        if (r.exitCode != 0) {
          fail('git ${args.join(' ')} failed: ${r.stdout}${r.stderr}');
        }
      }

      git(['init', '-q']);
      git(['config', 'user.email', 'test@example.com']);
      git(['config', 'user.name', 'Test']);
      git(['config', 'commit.gpgsign', 'false']);
      File('${root.path}/scripts/check_lib_src_tree.sh')
        ..createSync(recursive: true)
        ..writeAsStringSync(_read('scripts/check_lib_src_tree.sh'));
    }

    void commitAll(String message) {
      final r = Process.runSync('git', [
        'add',
        '-A',
      ], workingDirectory: root.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final c = Process.runSync('git', [
        'commit',
        '-q',
        '-m',
        message,
      ], workingDirectory: root.path);
      expect(c.exitCode, 0, reason: '${c.stdout}${c.stderr}');
    }

    Future<ProcessResult> runGuard({String? override}) {
      // `env -u` / an inline assignment makes the child hermetic: a bare
      // `environment: {}` map still inherits the parent's
      // ZORPHY_ALLOW_LIB_SRC_DELETIONS on this platform, so an ambient
      // override (set for the release's pre-publish gate) would otherwise
      // leak in and flip the fail-closed cases to exit 0.
      final command = override != null
          ? 'ZORPHY_ALLOW_LIB_SRC_DELETIONS=$override bash scripts/check_lib_src_tree.sh'
          : 'env -u ZORPHY_ALLOW_LIB_SRC_DELETIONS bash scripts/check_lib_src_tree.sh';
      return Process.run('bash', ['-c', command], workingDirectory: root.path);
    }

    setUp(() async {
      root = Directory.systemTemp.createTempSync('zorphy_lib_src_guard_');
      await initRepo();
    });

    tearDown(() => root.deleteSync(recursive: true));

    test('the guard script ships in scripts/', () {
      expect(
        File('$_repoRoot/scripts/check_lib_src_tree.sh').existsSync(),
        isTrue,
        reason: 'the release flow needs a lib/src tree-diff guard (#358)',
      );
    });

    test(
      'fails and names the deleted file when lib/src loses a module',
      () async {
        // Previous release carries the merge module...
        File('${root.path}/zorphy/lib/src/merge/merge.dart')
          ..createSync(recursive: true)
          ..writeAsStringSync('// merge barrel\n');
        File('${root.path}/zorphy/lib/src/keep.dart')
          ..createSync(recursive: true)
          ..writeAsStringSync('// kept\n');
        commitAll('release with merge module');
        Process.runSync('git', [
          'tag',
          'v9.9.9-dev.1',
        ], workingDirectory: root.path);

        // ...the release tree deletes it (the dev.6 silent-deletion shape).
        File('${root.path}/zorphy/lib/src/merge/merge.dart').deleteSync();
        commitAll('hygiene: drop merge module');

        final result = await runGuard();
        final out = '${result.stdout}\n${result.stderr}';

        expect(result.exitCode, 1, reason: out);
        expect(out, contains('zorphy/lib/src/merge/merge.dart'), reason: out);
      },
    );

    test('passes when no lib/src file was deleted', () async {
      File('${root.path}/zorphy/lib/src/merge/merge.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('// merge barrel\n');
      commitAll('release with merge module');
      Process.runSync('git', [
        'tag',
        'v9.9.9-dev.1',
      ], workingDirectory: root.path);

      // A pure addition / edit on top — nothing removed.
      File('${root.path}/zorphy/lib/src/merge/merge.dart')
          .writeAsStringSync('// merge barrel (edited)\n');
      File('${root.path}/zorphy/lib/src/new.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('// added\n');
      commitAll('add + edit, no deletion');

      final result = await runGuard();
      final out = '${result.stdout}\n${result.stderr}';

      expect(result.exitCode, 0, reason: out);
    });

    test(
      'an explicit override lets a deliberate deletion through loudly',
      () async {
        File('${root.path}/zorphy/lib/src/merge/merge.dart')
          ..createSync(recursive: true)
          ..writeAsStringSync('// merge barrel\n');
        commitAll('release with merge module');
        Process.runSync('git', [
          'tag',
          'v9.9.9-dev.1',
        ], workingDirectory: root.path);

        File('${root.path}/zorphy/lib/src/merge/merge.dart').deleteSync();
        commitAll('hygiene: drop merge module');

        final result = await runGuard(override: '1');
        final out = '${result.stdout}\n${result.stderr}';

        expect(result.exitCode, 0, reason: out);
        expect(out.toUpperCase(), contains('ALLOW'), reason: out);
      },
    );

    test('publish.sh runs the guard in the pre-publish gate', () {
      final script = _read('scripts/publish.sh');

      expect(
        script,
        contains('check_lib_src_tree.sh'),
        reason: 'the pre-publish gate must run the lib/src tree-diff guard',
      );

      final guardIndex = script.indexOf('check_lib_src_tree.sh');
      final publishIndex = script.indexOf('dart pub publish --force');
      expect(guardIndex, isNonNegative, reason: 'guard is wired in');
      expect(
        guardIndex < publishIndex,
        isTrue,
        reason: 'the guard must run before anything is published',
      );
    });
  });
}
