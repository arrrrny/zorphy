import 'dart:io';

import 'package:test/test.dart';

/// Regression gate for issue #1559: `scripts/publish.sh` must fail hard on a
/// non-duplicate `zorphy_annotation` publish error — aborting the release
/// BEFORE the downstream `zorphy`/`zorphy_migrator` publishes — and must treat
/// only pub.dev's exact duplicate-version phrase (`already exists` /
/// `already been published`) as idempotent, not any output containing the
/// substring "already".
///
/// The tests drive the REAL `scripts/publish.sh` in a throwaway monorepo
/// skeleton. The release tooling is stubbed on PATH (`sip`, `gh`) and `dart`
/// is stubbed except for `pub publish --force`, which emits real
/// pub.dev-shaped output with a controlled exit code per package from
/// `$STUB_BEHAVIOR/<pkg>.{code,out}`. The code under test — publish.sh's
/// publish sequence, its exit-status capture and its duplicate match — runs
/// unmodified; only the external commands it shells out to are stubbed, and a
/// local bare `origin` lets the post-publish pushes succeed offline.
///
/// They fail on a tree where the annotation publish is masked by `|| echo`
/// (downstream publishes still happen) or where the duplicate match is the
/// loose `grep -qi "already"` (an unrelated warning is mistaken for
/// already-published).

final Directory _repoRoot = Directory(
  Directory('${Directory.current.path}/..').resolveSymbolicLinksSync(),
);

const String _releaseVersion = '3.11.8';

/// The stub `dart`: controlled `pub publish --force` per package, a
/// package_config.json for the downstream-compat probe on `pub get`, and a
/// silent success otherwise.
const String _dartStub = r'''
#!/usr/bin/env bash
log="${STUB_LOG:-/dev/null}"
behavior="${STUB_BEHAVIOR:-}"
pkg="$(basename "$PWD")"
if [ "${1:-}" = "pub" ] && [ "${2:-}" = "publish" ]; then
    code=0; out=""
    [ -n "$behavior" ] && [ -f "$behavior/$pkg.code" ] && code="$(cat "$behavior/$pkg.code")"
    [ -n "$behavior" ] && [ -f "$behavior/$pkg.out" ] && out="$(cat "$behavior/$pkg.out")"
    printf 'PUBLISH %s exit=%s :: %s\n' "$pkg" "$code" "$(printf '%s' "$out" | head -1)" >> "$log"
    printf '%s\n' "$out"
    exit "$code"
fi
if [ "${1:-}" = "pub" ] && [ "${2:-}" = "get" ]; then
    if [ -n "${ZORPHY_DOWNSTREAM_ZURAFFA_CORE:-}" ]; then
        mkdir -p .dart_tool
        printf '{"configVersion":1,"packages":[{"name":"zuraffa_core","rootUri":"file://%s","packageUri":"lib/","languageVersion":"3.0","type":"package"}]}\n' \
            "$ZORPHY_DOWNSTREAM_ZURAFFA_CORE" > .dart_tool/package_config.json
    fi
    exit 0
fi
printf 'DART %s %s\n' "$pkg" "$*" >> "$log"
exit 0
''';

/// The stub `gh`: an empty merged-PR inventory for the orphan sweep and
/// success everywhere else (PR creation / release are not under test).
const String _ghStub = r'''
#!/usr/bin/env bash
if [ "${1:-}" = "pr" ] && [ "${2:-}" = "list" ]; then
    echo '[]'
    exit 0
fi
exit 0
''';

class Harness {
  Harness._(
    this.tmp,
    this.repo,
    this.bin,
    this.behavior,
    this.log,
    this.fixture,
  );

  final Directory tmp;
  final Directory repo;
  final Directory bin;
  final Directory behavior;
  final String log;
  final Directory fixture;

  /// Builds the skeleton and returns the harness. Call [dispose] to clean up.
  static Harness build() {
    final tmp = Directory.systemTemp.createTempSync('zorphy-1559-');
    final repo = Directory('${tmp.path}/repo')..createSync();
    final bin = Directory('${tmp.path}/bin')..createSync();
    final behavior = Directory('${tmp.path}/behavior')..createSync();
    final fixture = Directory('${tmp.path}/fixture/zuraffa_core')
      ..createSync(recursive: true);

    _writeExecutable('${bin.path}/dart', _dartStub);
    _writeExecutable('${bin.path}/sip', '#!/usr/bin/env bash\nexit 0\n');
    _writeExecutable('${bin.path}/gh', _ghStub);

    // Monorepo skeleton at the PREVIOUS version; the script under test
    // releases _releaseVersion, so the version bumps create real changes.
    _writePackage(repo, 'zorphy_annotation', '3.11.7');
    _writePackage(repo, 'zorphy', '3.11.7', dependsOnAnnotation: true);
    _writePackage(repo, 'zorphy_migrator', '3.11.7', dependsOnAnnotation: true);
    _write(repo, 'CHANGELOG.md', '# changelog\n\n## [Unreleased]\n\n- work\n');

    // Post-publish artifacts the script copies back / regenerates.
    Directory('${repo.path}/zorphy/example').createSync(recursive: true);
    _write(repo, 'zorphy/example/pubspec.lock', '# lock\n');
    // Mirror the real repo: zorphy_migrator/example carries a pubspec.lock
    // that the post-publish verification copies back.
    Directory('${repo.path}/zorphy_migrator/example')
        .createSync(recursive: true);
    _write(repo, 'zorphy_migrator/example/pubspec.lock', '# lock\n');
    _write(repo, 'zorphy/api.txt', '// api\n');
    _write(
      repo,
      'zorphy/test/release/dependency_constraints_unchanged_test.dart',
      '// snapshot\n',
    );
    // The real checkout ignores .dart_tool/ (repo .gitignore line 72); without
    // it the stub `dart pub get` leaves an untracked package_config.json in
    // each package, which the #1569 dirty-tree guard correctly refuses to
    // commit — aborting the release before publish and masking the #1559
    // behavior under test. The fixture must mirror the real layout.
    _write(repo, '.gitignore', '.dart_tool/\n');

    // The real gate scripts and the real script under test.
    _copy(repo, 'scripts/publish.sh', 'scripts/publish.sh');
    for (final s in [
      'check_internal_constraints.sh',
      'check_version_sync.sh',
      'check_downstream_compat.sh',
      'check_lib_src_tree.sh',
      'sweep_merged_content.sh',
    ]) {
      _copy(repo, 'scripts/$s', 'scripts/$s');
    }
    _copy(
      repo,
      'zorphy/tool/api_summary_regenerate.sh',
      'zorphy/tool/api_summary_regenerate.sh',
    );

    // A stubbed downstream zuraffa_core for the compat probe's seam.
    _write(
      fixture,
      'pubspec.yaml',
      'name: zuraffa_core\nversion: 3.0.0\nenvironment:\n  sdk: ^3.0.0\n'
          'dependencies:\n  zorphy_annotation: ^3.11.8\n',
    );
    _write(fixture, 'lib/zuraffa_core.dart', '// fixture\n');

    // Git repo with a local bare origin so the script's pushes succeed offline.
    _git(repo, ['init', '-b', 'master']);
    _git(repo, ['config', 'user.email', 'harness@example.com']);
    _git(repo, ['config', 'user.name', 'Harness']);
    // .gitignore prevents .dart_tool/ from triggering the #1569 dirty-tree guard.
    _write(repo, '.gitignore', '.dart_tool/\n*.iml\n');
    _git(repo, ['add', '-A']);
    _git(repo, ['commit', '-m', 'skeleton']);
    _git(tmp, ['init', '--bare', 'origin.git']);
    _git(repo, ['remote', 'add', 'origin', '${tmp.path}/origin.git']);

    return Harness._(tmp, repo, bin, behavior, '${tmp.path}/log', fixture);
  }

  void dispose() => tmp.deleteSync(recursive: true);

  /// Sets the per-package publish behavior and runs publish.sh, returning the
  /// result and the stub log.
  Future<ProcessResult> runRelease({
    required Map<String, List<String>> behaviors,
  }) async {
    for (final e in behaviors.entries) {
      _write(behavior, '${e.key}.code', '${e.value[0]}\n');
      _write(behavior, '${e.key}.out', '${e.value[1]}\n');
    }
    final env = {
      'PATH': '${bin.path}:${Platform.environment['PATH']}',
      'STUB_LOG': log,
      'STUB_BEHAVIOR': behavior.path,
      'ZORPHY_DOWNSTREAM_ZURAFFA_CORE': fixture.path,
      'ZORPHY_EMITTER_SMOKE': '0',
      'ZORPHY_PUBLISH_MAX_ATTEMPTS': '1',
      'ZORPHY_PUBLISH_RETRY_DELAY': '0',
      // Offline sweep: an explicitly-set (empty) merged-PR inventory means
      // "no merged PRs" and passes, rather than the gh path failing closed.
      'GH_PR_LIST_JSON': '',
      'HOME': Platform.environment['HOME'] ?? '/root',
      'GIT_TERMINAL_PROMPT': '0',
    };
    return await Process.run(
      'bash',
      ['${repo.path}/scripts/publish.sh', _releaseVersion, 'harness test'],
      workingDirectory: repo.path,
      environment: env,
    );
  }

  String get logContents {
    final f = File(log);
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  static void _writePackage(
    Directory repo,
    String name,
    String version, {
    bool dependsOnAnnotation = false,
  }) {
    final dir = Directory('${repo.path}/$name')..createSync();
    final deps = dependsOnAnnotation
        ? 'dependencies:\n  zorphy_annotation: ^3.11.7\n'
        : '';
    _write(
      dir,
      'pubspec.yaml',
      'name: $name\nversion: $version\nenvironment:\n  sdk: ^3.0.0\n$deps',
    );
    _write(
      dir,
      'CHANGELOG.md',
      '# $name changelog\n\n## [Unreleased]\n\n- work\n',
    );
    // zorphy_annotation does not carry lib/src/version.dart; only create it
    // for the packages that actually have it, so the #1569 dirty-tree guard
    // does not abort on an untracked file.
    if (name != 'zorphy_annotation') {
      _write(
        dir,
        'lib/src/version.dart',
        "const String packageVersion = '$version';\n",
      );
    }
    _write(dir, 'pubspec.lock', '# lock\n');
  }

  static void _write(Directory dir, String relative, String content) {
    final f = File('${dir.path}/$relative')..createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  static void _writeExecutable(String path, String content) {
    final f = File(path)..createSync(recursive: true);
    f.writeAsStringSync(content);
    Process.runSync('chmod', ['+x', path]);
  }

  static void _copy(Directory repo, String fromRelative, String toRelative) {
    final src = File('${_repoRoot.path}/$fromRelative');
    final target = File('${repo.path}/$toRelative')
      ..createSync(recursive: true);
    target.writeAsStringSync(src.readAsStringSync());
    // Preserve the executable bit (the script under test and the post-publish
    // regenerator are executed directly, not via `bash`).
    Process.runSync('chmod', ['+x', target.path]);
  }

  static void _git(Directory dir, List<String> args) {
    final r = Process.runSync('git', ['-C', dir.path, ...args]);
    if (r.exitCode != 0) {
      throw StateError('git ${args.join(' ')} failed: ${r.stderr}');
    }
  }
}

void main() {
  late Harness h;

  setUp(() => h = Harness.build());
  tearDown(() => h.dispose());

  group('issue #1559 — zorphy_annotation publish failure handling', () {
    test('non-duplicate zorphy_annotation publish failure aborts before downstream publishes', () async {
      final result = await h.runRelease(
        behaviors: {
          'zorphy_annotation': ['1', 'Error: Unauthorized'], // non-duplicate
          'zorphy': ['0', 'Publishing zorphy...'],
          'zorphy_migrator': ['0', 'Publishing zorphy_migrator...'],
        },
      );
      final log = h.logContents;

      // The annotation publish was attempted and failed.
      expect(
        log,
        contains('PUBLISH zorphy_annotation exit=1'),
        reason: 'the annotation publish must be attempted',
      );

      // Downstream packages must NOT have been published: the release
      // aborted at the annotation step (issue #1559, AC1).
      expect(
        log,
        isNot(contains('PUBLISH zorphy exit=0')),
        reason:
            'a non-duplicate zorphy_annotation failure must abort the '
            'release before publishing zorphy (#1559 AC1)',
      );
      expect(
        log,
        isNot(contains('PUBLISH zorphy_migrator exit=0')),
        reason:
            'a non-duplicate zorphy_annotation failure must abort the '
            'release before publishing zorphy_migrator (#1559 AC1)',
      );

      // The script exits non-zero (it did not silently succeed).
      expect(
        result.exitCode,
        isNot(0),
        reason: 'the release must fail, not warn-and-continue',
      );
    });

    test(
      'exact duplicate-version response stays idempotent and proceeds',
      () async {
        final result = await h.runRelease(
          behaviors: {
            'zorphy_annotation': [
              '1',
              'Error: already exists',
            ], // duplicate phrase
            'zorphy': ['0', 'Publishing zorphy...'],
            'zorphy_migrator': ['0', 'Publishing zorphy_migrator...'],
          },
        );
        final log = h.logContents;

        // The duplicate is treated as success, not a failure: downstream
        // packages are published (issue #1559 AC2, idempotency).
        expect(
          log,
          contains('PUBLISH zorphy exit=0'),
          reason: 'an already-published zorphy_annotation must not block zorphy (AC2)',
        );
        expect(
          log,
          contains('PUBLISH zorphy_migrator exit=0'),
          reason: 'an already-published zorphy_annotation must not block zorphy_migrator (AC2)',
        );
        // The release completes — the duplicate did not abort it.
        expect(
          result.exitCode,
          0,
          reason:
              'an exact duplicate-version response must not fail the release (AC2); '
              'stdout/stderr: ${result.stdout}\n${result.stderr}',
        );
      },
    );

    test(
      'unrelated "already" warning is not mistaken for a duplicate',
      () async {
        final result = await h.runRelease(
          behaviors: {
            'zorphy_annotation': [
              '1',
              'Warning: dependency already cached\nError: 500 Internal Server Error',
            ],
            'zorphy': ['0', 'Publishing zorphy...'],
            'zorphy_migrator': ['0', 'Publishing zorphy_migrator...'],
          },
        );
        final log = h.logContents;

        // The loose `grep -qi "already"` would treat this as duplicate and
        // publish downstream; the tightened match must not (issue #1559,
        // "tighten duplicate check").
        expect(
          log,
          isNot(contains('PUBLISH zorphy exit=0')),
          reason:
              'an unrelated warning containing "already" must not count as '
              'already-published (#1559 tightened duplicate check)',
        );
        expect(
          log,
          isNot(contains('PUBLISH zorphy_migrator exit=0')),
          reason: 'same — zorphy_migrator must not be published (#1559)',
        );
        expect(
          result.exitCode,
          isNot(0),
          reason: 'a non-duplicate failure must fail the release',
        );
      },
    );
  });
}
