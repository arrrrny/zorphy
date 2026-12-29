import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Regression gate for issue #1120: the monorepo runs its per-package work
/// through `sip_cli` (`scripts.yaml`) and manages git hooks through `hooksman`,
/// while `scripts/publish.sh` keeps every two-phase release invariant.
///
/// This test runs with the `zorphy` package as cwd (the documented
/// `dart test` invocation); the monorepo root is its parent directory.

final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

String _read(String relative) =>
    File('$_repoRoot/$relative').readAsStringSync();

bool _exists(String relative) => File('$_repoRoot/$relative').existsSync();

/// Every scalar string inside [node], depth-first.
Iterable<String> _scalars(dynamic node) sync* {
  if (node is YamlMap) {
    for (final value in node.values) {
      yield* _scalars(value);
    }
  } else if (node is YamlList) {
    for (final value in node) {
      yield* _scalars(value);
    }
  } else if (node is String) {
    yield node;
  }
}

void main() {
  /// The packages every monorepo task must cover.
  const packages = [
    'zorphy_annotation',
    'zorphy',
    'zorphy_migrator',
    'zorphy/example',
  ];

  group('scripts.yaml (sip_cli)', () {
    late YamlMap scripts;

    setUpAll(() {
      scripts = loadYaml(_read('scripts.yaml')) as YamlMap;
    });

    dynamic script(String dotted) {
      dynamic node = scripts;
      for (final part in dotted.split('.')) {
        node = (node as YamlMap)[part];
      }
      return node;
    }

    for (final task in ['analyze', 'format', 'test', 'pub.get']) {
      test('$task orchestrates every monorepo package', () {
        final node = script(task);
        expect(node, isNotNull, reason: 'scripts.yaml has no $task script');
        final commands = _scalars(node).join('\n');
        for (final pkg in packages) {
          expect(
            commands,
            contains('cd $pkg &&'),
            reason: '$task never runs in $pkg:\n$commands',
          );
        }
      });
    }

    test('every test command caps concurrency on the shared host', () {
      final commands = _scalars(scripts)
          .where((command) => command.contains('dart test'))
          .toList();
      expect(commands, isNotEmpty, reason: 'scripts.yaml has no dart test');
      for (final command in commands) {
        expect(
          command,
          contains('dart test -j 2'),
          reason: 'missing the shared-host cap: $command',
        );
      }
    });
  });

  group('hooksman git hooks', () {
    test('pre-commit checks staged format, analyze, version sync and TDD', () {
      final hook = _read('hooks/pre_commit.dart');
      expect(hook, contains('PreCommitHook'));
      expect(hook, contains('dart format --output=none --set-exit-if-changed'));
      expect(hook, contains('dart analyze --fatal-infos'));
      expect(hook, contains('scripts/check_version_sync.sh'));
      expect(hook, contains('scripts/tdd_artifact_gate.sh'));
    });

    test('pre-push runs the stacked-PR integrity gate', () {
      final hook = _read('hooks/pre_push.sh');
      expect(hook, contains('scripts/check_stacked_pr_integrity.sh'));
      // STACK_REBASE_OK=1 is the documented bypass read by the gate itself;
      // the hook must never clear or override it.
      expect(hook, isNot(contains('unset STACK_REBASE_OK')));
      expect(hook, isNot(contains('STACK_REBASE_OK=0')));
    });

    test('hooks are registered by hooksman, not a hand-rolled hooksPath', () {
      expect(
        _exists('scripts/install_hooks.sh'),
        isFalse,
        reason: 'hooksman register replaces the manual installer',
      );
      expect(
        _exists('scripts/git-hooks/pre-push'),
        isFalse,
        reason: 'hooksman replaces the tracked hook directory',
      );

      final pubspec = loadYaml(_read('pubspec.yaml')) as YamlMap;
      final devDependencies = pubspec['dev_dependencies'] as YamlMap;
      expect(devDependencies.keys, contains('hooksman'));

      expect(
        _read('.gitignore'),
        contains('hooks/_'),
        reason: 'hooksman shims are generated, never committed',
      );
    });
  });

  group('scripts/publish.sh release invariants', () {
    test('delegates pub loops to sip but keeps every release guard', () {
      final publish = _read('scripts/publish.sh');
      for (final invariant in [
        r'git clone "file://$REPO_ROOT"',
        'check_internal_constraints.sh',
        '--enforce-lockfile',
        'check_downstream_compat.sh',
        'check_lib_src_tree.sh',
        r'annotation-v$VERSION',
        r'migrator-v$VERSION',
        'sip run pub get',
      ]) {
        expect(
          publish,
          contains(invariant),
          reason: 'publish.sh lost: $invariant',
        );
      }
    });

    test('run_analyze.sh delegates to the scripts.yaml analyze task', () {
      final script = _read('scripts/run_analyze.sh');
      expect(script, contains('sip run analyze'));
    });
  });

  group('scripts/check_internal_constraints.sh SemVer key (issue #1463 finding 9)', () {
    test('key orders pre-releases below release and keeps dev/rc distinct', () {
      // The old key flattened the pre-release into a numeric 4th group, which
      // inverted `3.0.0-dev.5 > 3.0.0` and equated `-dev.1` with `-rc.1`.
      // Extract key() from the script (not sourceable — it executes on source)
      // and assert the ordering via the emitted key strings (fixed-width, so
      // Dart's lexicographic compare equals numeric order).
      final script = _read('scripts/check_internal_constraints.sh');
      final start = script.indexOf('key() {');
      expect(start, greaterThan(-1), reason: 'key() not found in the script');
      final end = script.indexOf('\n}', start);
      expect(end, greaterThan(-1), reason: 'key() closing brace not found');
      final keyFn = script.substring(start, end + 2);

      String keyOf(String version) {
        final ProcessResult r = Process.runSync('bash', <String>[
          '-c',
          '$keyFn\nkey "$version"',
        ]);
        expect(r.exitCode, 0, reason: r.stderr as String);
        return (r.stdout as String).trim();
      }

      final dev5 = keyOf('3.0.0-dev.5');
      final rel = keyOf('3.0.0');
      final dev1 = keyOf('3.0.0-dev.1');
      final rc1 = keyOf('3.0.0-rc.1');
      expect(dev5, isNotEmpty);
      expect(
        dev5.compareTo(rel),
        lessThan(0),
        reason: '3.0.0-dev.5 must be BELOW 3.0.0 (old key inverted this)',
      );
      expect(
        dev1,
        isNot(equals(rc1)),
        reason: '3.0.0-dev.1 must not equal 3.0.0-rc.1 (old key equated this)',
      );
      expect(
        dev1.compareTo(rc1),
        lessThan(0),
        reason: '3.0.0-dev.1 < 3.0.0-rc.1',
      );
      expect(rel.compareTo(keyOf('3.0.0')), isZero);
      expect((keyOf('3.0.0')).compareTo(keyOf('3.0.1')), lessThan(0));
    });
  });
}
