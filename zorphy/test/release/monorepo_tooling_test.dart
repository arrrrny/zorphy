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
}
