import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Release-artifact gate: what a release has to move besides the pubspecs.
///
/// `3.0.1` reached pub.dev with no git tag, no GitHub release and every README
/// still advertising `^3.0.0` — the published landing page pointed consumers at
/// a three-releases-old line, and "did the release happen" had to be
/// reconstructed from pub.dev. This suite pins the two artifacts that close
/// that gap into the tree and the release script:
///
///  * every README/docs install snippet advertises the version being released;
///  * `publish.sh` creates the GitHub release automatically, after the tags are
///    pushed, idempotently.
///
/// Same structural-assertion style as `release_gate_test.dart` and
/// `two_phase_release_gate_test.dart`: the script contract is pinned by reading
/// `scripts/publish.sh` as text.

final String _repoRoot = Directory(
  '${Directory.current.path}/..',
).resolveSymbolicLinksSync();

String _read(String relative) =>
    File('$_repoRoot/$relative').readAsStringSync();

/// Extracts a bash function body: from the `<name>() {` line to the next line
/// that is a lone `}` at column 0. Returns null when it is not defined.
String? _functionBody(String script, String name) {
  final lines = script.split('\n');
  final start = lines.indexWhere(
    (l) => RegExp('^\\s*${RegExp.escape(name)}\\s*\\(\\)\\s*\\{').hasMatch(l),
  );
  if (start < 0) return null;
  final body = <String>[];
  for (var i = start; i < lines.length; i++) {
    if (i > start && lines[i] == '}') break;
    body.add(lines[i]);
  }
  return body.join('\n');
}

/// The version being released, from the package the docs install.
String _releaseVersion() {
  final pubspec = loadYaml(_read('zorphy/pubspec.yaml')) as YamlMap;
  return pubspec['version'] as String;
}

/// Every install snippet line in [source] for [package], as
/// `<package>: <constraint>`.
List<String> _installConstraints(String source, String package) {
  final pattern = RegExp(
    '^[ \t]*${RegExp.escape(package)}:[ \t]*(\\^\\S+)[ \t]*\$',
    multiLine: true,
  );
  return pattern.allMatches(source).map((m) => m.group(1)!).toList();
}

void main() {
  group('README install snippets (release artifact)', () {
    // The files the release script rewrites; each must agree with the version
    // it is about to publish.
    const versionFiles = <String>[
      'README.md',
      'zorphy/README.md',
      'zorphy_annotation/README.md',
      'zorphy_migrator/README.md',
      'website/src/content/docs/guides/intro.md',
    ];

    test('every install snippet advertises the version being released', () {
      final version = _releaseVersion();
      final constraint = '^$version';
      final checked = <String>{};

      for (final file in versionFiles) {
        if (!File('$_repoRoot/$file').existsSync()) continue;
        final source = _read(file);
        for (final package in const ['zorphy', 'zorphy_annotation']) {
          for (final found in _installConstraints(source, package)) {
            expect(
              found,
              constraint,
              reason:
                  '$file advertises $package: $found but the release ships '
                  '$version — publish.sh must sync it with the release commit',
            );
            checked.add('$file:$package');
          }
        }
      }

      expect(
        checked,
        containsAll(<String>[
          'README.md:zorphy',
          'README.md:zorphy_annotation',
          'zorphy/README.md:zorphy',
          'zorphy_annotation/README.md:zorphy_annotation',
        ]),
        reason: 'the release READMEs still carry install snippets to check',
      );
    });

    test(
      'the release changelog carries a section for the released version',
      () {
        final version = _releaseVersion();
        expect(
          _read('zorphy/CHANGELOG.md'),
          contains('## [$version]'),
          reason:
              'zorphy/CHANGELOG.md must document $version: the GitHub release '
              'body is taken from that section',
        );
      },
    );
  });

  group('automatic GitHub release', () {
    test('publish.sh syncs README versions before the release commit', () {
      final script = _read('scripts/publish.sh');

      final syncIndex = script.indexOf('sync_readme_versions "\$REPO_ROOT"');
      final commitIndex = script.indexOf('chore: release v\$VERSION');

      expect(
        syncIndex,
        isNonNegative,
        reason: 'the README sync is invoked from the release flow',
      );
      expect(commitIndex, isNonNegative, reason: 'the release commit exists');
      expect(
        syncIndex < commitIndex,
        isTrue,
        reason:
            'README versions must land in the release commit, not after it '
            '(the version being released is known before publishing)',
      );
    });

    test('the pre-publish gate advances the constraint snapshot with it', () {
      final body = _functionBody(
        _read('scripts/publish.sh'),
        'pre_publish_gate',
      );
      expect(body, isNotNull);

      // The gate rewrites the internal constraint to ^<version> in its
      // throwaway clone to check the post-publish shape and then runs
      // `dart test test/release/` in that same clone. If the per-release
      // snapshot is not advanced too, the gate fails on a tree the release
      // never commits (`^<prev>` pinned, `^<version>` read) and aborts the
      // whole release before publishing.
      final rewrite = body!.indexOf(r'zorphy_annotation: ^$VERSION');
      final snapshot = body.indexOf(r'$CONSTRAINT_SNAPSHOT');

      expect(rewrite, isNonNegative, reason: 'the constraint rewrite is there');
      expect(
        snapshot,
        isNonNegative,
        reason: 'the gate advances the constraint snapshot',
      );
      expect(
        snapshot > rewrite,
        isTrue,
        reason:
            'the snapshot advance follows the constraint rewrite, so the '
            'clone the gate tests is self-consistent',
      );
    });

    test('the pre-publish gate tells the sweep which GitHub repo to read', () {
      final body = _functionBody(
        _read('scripts/publish.sh'),
        'pre_publish_gate',
      );
      expect(body, isNotNull);

      // The sweep reads its merged-PR inventory from the GitHub API, and the
      // gate runs it inside a `file://` clone that has no GitHub remote for
      // `gh` to resolve. Without an explicit slug the sweep fails closed and
      // aborts every release, however healthy master is.
      expect(body, contains('sweep_merged_content.sh'));
      expect(
        body,
        contains('GH_REPO='),
        reason: 'the gate passes the repo slug to the sweep',
      );
      expect(
        _read('scripts/publish.sh'),
        contains('github_repo_slug()'),
        reason: 'the slug is derived from origin, never hardcoded',
      );
    });

    test('publish.sh creates the GitHub release after pushing the tags', () {
      final script = _read('scripts/publish.sh');

      final tagPushIndex = script.indexOf('git push origin --tags');
      final releaseIndex = script.indexOf('\ncreate_github_release\n');

      expect(
        script,
        contains('create_github_release()'),
        reason: 'the GitHub release step is defined',
      );
      expect(
        tagPushIndex,
        isNonNegative,
        reason: 'the tags are pushed by the release script',
      );
      expect(
        releaseIndex,
        isNonNegative,
        reason: 'the GitHub release step is invoked by the release flow',
      );
      expect(
        releaseIndex > tagPushIndex,
        isTrue,
        reason:
            'gh release create needs the tag on the remote: the release step '
            'must run after the tag push',
      );
    });

    test('the GitHub release step is idempotent and dry-run aware', () {
      final script = _read('scripts/publish.sh');
      final start = script.indexOf('create_github_release() {');
      expect(start, isNonNegative);

      final body = script.substring(start, script.indexOf('\n}\n', start));

      expect(
        body,
        contains('gh release create'),
        reason: 'the step creates a GitHub release',
      );
      expect(
        body,
        contains('gh release view'),
        reason:
            'a re-run must report the existing release instead of failing '
            'after the tag is already pushed',
      );
      expect(
        body,
        contains('--prerelease'),
        reason: 'a -dev/-rc release must not become the repository latest',
      );
      expect(
        body,
        contains('dry-run'),
        reason: '--dry-run must plan the release without creating it',
      );
    });
  });
}
