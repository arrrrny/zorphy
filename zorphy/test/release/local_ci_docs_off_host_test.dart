import 'dart:io';

import 'package:test/test.dart';

/// `scripts/local_ci.sh` - the docs build's host-Node guard (issue #1246).
///
/// `website/package.json` declares `engines.node`, and the docs workflow pins
/// the same engine through `actions/setup-node`. Locally that action cannot
/// install a Node - the engine only probes that `node` exists - so the host's
/// Node decides the Astro build, and Astro refuses to start below the declared
/// engine. That painted the docs `build` job red on every older host, and each
/// merge gate paid a full run to classify a host fact. The adapter reports the
/// docs build `INCONCLUSIVE-OFF-HOST` and leaves `docs-build.yml` out of the
/// plan - the same non-blocking shape the engine gives a `macos-*` job on a
/// Linux host.
///
/// Every case runs the real script against a fake `dart` and a fake `node` on
/// PATH, so the decision under test is the script's, not a re-implementation.
void main() {
  final script = File('${Directory.current.parent.path}/scripts/local_ci.sh');

  late Directory tmp;
  late Directory toolBin;
  late File dartLog;

  void writeEngines(String range) {
    File('${tmp.path}/repo/website/package.json').writeAsStringSync(
      '{"name": "zorphy-docs", "private": true, '
      '"engines": {"node": "$range"}}\n',
    );
  }

  /// A fake `node` reporting [version]; with [present] false nothing named
  /// `node` is left on the PATH pinned below.
  void writeNode(String version, {bool present = true}) {
    final node = File('${tmp.path}/bin/node');
    if (!present) {
      if (node.existsSync()) node.deleteSync();
      return;
    }
    node.writeAsStringSync('#!/usr/bin/env bash\necho v$version\n');
    Process.runSync('chmod', ['+x', node.path]);
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('local_ci_docs_off_host_');
    Directory('${tmp.path}/bin').createSync();
    // A PATH of symlinks to only the tools the script needs: /usr/bin and
    // /bin are left out so the "no node" case really has none, even on a
    // Linux host whose apt-installed nodejs lives in /usr/bin.
    toolBin = Directory('${tmp.path}/tools')..createSync();
    for (final name in [
      'bash',
      'awk',
      'basename',
      'cut',
      'dirname',
      'grep',
      'head',
      'sed',
    ]) {
      final target = Process.runSync('sh', [
        '-c',
        'command -v "\$1"',
        'sh',
        name,
      ]).stdout.toString().trim();
      expect(target, isNotEmpty, reason: 'the test host has no $name');
      Link('${toolBin.path}/$name').createSync(target);
    }
    Directory('${tmp.path}/repo/scripts').createSync(recursive: true);
    Directory('${tmp.path}/repo/website').createSync(recursive: true);
    Directory('${tmp.path}/repo/.github/workflows').createSync(recursive: true);
    script.copySync('${tmp.path}/repo/scripts/local_ci.sh');
    File('${Directory.current.parent.path}/scripts/zci_engine.sh')
        .copySync('${tmp.path}/repo/scripts/zci_engine.sh');
    for (final name in ['ci.yaml', 'dart.yml', 'docs-build.yml']) {
      File('${tmp.path}/repo/.github/workflows/$name')
          .writeAsStringSync('name: $name\n');
    }
    writeEngines('>=22.23.4');
    dartLog = File('${tmp.path}/dart.log');
    final dart = File('${tmp.path}/bin/dart')
      ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DART_LOG"
if [ "$1" = pub ] && [ "$2" = global ] && [ "$3" = list ]; then
  printf '%s\n' "zuraffa_ci 1.0.0"
  exit 0
fi
exit 0
''');
    Process.runSync('chmod', ['+x', dart.path]);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  ProcessResult run(List<String> args) {
    return Process.runSync(
      'bash',
      ['${tmp.path}/repo/scripts/local_ci.sh', ...args],
      environment: {
        // Only the tools the script needs - no /usr/bin or /bin.
        'PATH': '${toolBin.path}:${tmp.path}/bin',
        'DART_LOG': dartLog.path,
        'ZURAFFA_CI_VERSION': '^1.0.0',
        'HOME': tmp.path,
      },
    );
  }

  String engineCall() => dartLog.readAsLinesSync().last;

  test('an older host node leaves the docs build out of the plan', () {
    writeNode('22.22.3');

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, contains('INCONCLUSIVE-OFF-HOST'));
    expect(result.stderr, contains('docs-build.yml'));
    final call = engineCall();
    expect(call, contains('--workflow ci.yaml'));
    expect(call, contains('--workflow dart.yml'));
    expect(call, isNot(contains('--workflow docs-build.yml')));
  });

  test('a host node at the declared engine runs the docs build', () {
    writeNode('22.23.4');

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, isNot(contains('INCONCLUSIVE-OFF-HOST')));
    expect(engineCall(), isNot(contains('--workflow')));
  });

  test('a newer host node runs the docs build', () {
    writeNode('23.0.0');

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, isNot(contains('INCONCLUSIVE-OFF-HOST')));
    expect(engineCall(), isNot(contains('--workflow')));
  });

  test('a host node above a caret upper bound leaves the docs build out', () {
    writeEngines('^22.23.4');
    writeNode('23.0.0');

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, contains('INCONCLUSIVE-OFF-HOST'));
    expect(engineCall(), isNot(contains('--workflow docs-build.yml')));
  });

  test('a host node inside a caret range runs the docs build', () {
    writeEngines('^22.23.4');
    writeNode('22.30.0');

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, isNot(contains('INCONCLUSIVE-OFF-HOST')));
    expect(engineCall(), isNot(contains('--workflow')));
  });

  test('a host node above a tilde upper bound leaves the docs build out', () {
    writeEngines('~22.23.4');
    writeNode('22.24.0');

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, contains('INCONCLUSIVE-OFF-HOST'));
  });

  test('a dependency named node before engines does not set the floor', () {
    writeNode('22.22.3');
    File('${tmp.path}/repo/website/package.json').writeAsStringSync(
      '{"name": "zorphy-docs", "private": true, '
      '"devDependencies": {"node": ">=1.0.0"}, '
      '"engines": {"node": ">=22.23.4"}}\n',
    );

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, contains('INCONCLUSIVE-OFF-HOST'));
  });

  test('a host without node leaves the docs build out of the plan', () {
    writeNode('ignored', present: false);

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, contains('INCONCLUSIVE-OFF-HOST'));
    expect(result.stderr, contains('node'));
    final call = engineCall();
    expect(call, contains('--workflow ci.yaml'));
    expect(call, isNot(contains('--workflow docs-build.yml')));
  });

  test('an explicit --workflow keeps the docs build', () {
    writeNode('22.22.3');

    final result = run(['--plan', '--workflow', 'docs-build.yml']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, isNot(contains('INCONCLUSIVE-OFF-HOST')));
    final call = engineCall();
    expect(call, contains('--workflow docs-build.yml'));
    expect(call, isNot(contains('--workflow ci.yaml')));
  });

  test('an explicit --job keeps the docs build', () {
    writeNode('22.22.3');

    final result = run(['--plan', '--job', 'build']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, isNot(contains('INCONCLUSIVE-OFF-HOST')));
    expect(engineCall(), isNot(contains('--workflow')));
  });

  test('a range with no readable floor runs as before', () {
    writeNode('22.22.3');
    writeEngines('<23');

    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, isNot(contains('INCONCLUSIVE-OFF-HOST')));
    expect(engineCall(), isNot(contains('--workflow')));
  });

  test('--list still lists the docs workflow', () {
    writeNode('22.22.3');

    final result = run(['--list']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, isNot(contains('INCONCLUSIVE-OFF-HOST')));
    expect(engineCall(), isNot(contains('--workflow')));
  });
}
