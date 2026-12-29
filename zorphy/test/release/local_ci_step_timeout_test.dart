import 'dart:io';

import 'package:test/test.dart';

/// `scripts/local_ci.sh` - the per-step timeout ceiling (issue #1218).
///
/// The full zorphy suite under coverage ran 45+ minutes on a loaded host with
/// the CPU advancing the whole time (no hang), and the engine's 45-minute
/// per-step default SIGTERM'd it - so a merge task could never certify the
/// suite through the local gate (issue #1218). 90m was still too tight: the
/// suite is healthy but slow, and a cold start or loaded host runs past 90m
/// before it finishes, so the coverage step was SIGTERM'd mid-suite and the
/// gate could not exit 0 (issue #1499 - the reporter watched it at 60m+ with
/// the file counter stuck at 0/355 while the tests kept passing). The adapter
/// raises the default to 2h - the same fix #1218/#1219 applied, sized to this
/// host's cold/loaded worst case; an explicit `--step-timeout`/`--timeout`
/// from the caller still wins. A subcommand is never dispatched through the
/// adapter (it always passes `--repo` first, and the engine dispatches only
/// at argv[1]), so every invocation is read by the engine's main parser.
///
/// Every case runs the real script against a fake `dart` on PATH, so the
/// decision under test is the script's, not a re-implementation of it.
void main() {
  final script = File('${Directory.current.parent.path}/scripts/local_ci.sh');

  late Directory tmp;
  late File dartLog;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('local_ci_step_timeout_');
    Directory('${tmp.path}/bin').createSync();
    Directory('${tmp.path}/repo/scripts').createSync(recursive: true);
    script.copySync('${tmp.path}/repo/scripts/local_ci.sh');
    File('${Directory.current.parent.path}/scripts/zci_engine.sh')
        .copySync('${tmp.path}/repo/scripts/zci_engine.sh');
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

  ProcessResult run(List<String> args, {String package = ''}) {
    return Process.runSync(
      'bash',
      ['${tmp.path}/repo/scripts/local_ci.sh', ...args],
      environment: {
        'PATH': '${tmp.path}/bin:${Platform.environment['PATH']}',
        'DART_LOG': dartLog.path,
        'ZURAFFA_CI_VERSION': '^1.0.0',
        'ZURAFFA_CI_PACKAGE': package,
        'HOME': tmp.path,
      },
    );
  }

  String engineCall() => dartLog.readAsLinesSync().last;

  test('the bare gate carries a 2h step ceiling by default', () {
    final result = run(['--plan']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(engineCall(), contains('--step-timeout 2h'));
  });

  test('the zero-argument invocation carries the same default', () {
    final result = run([]);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(engineCall(), contains('--step-timeout 2h'));
  });

  test('a local checkout invocation carries the same default', () {
    final package = Directory('${tmp.path}/zuraffa_ci')..createSync();
    File('${package.path}/pubspec.yaml')
        .writeAsStringSync('name: zuraffa_ci\n');

    final result = run(['--plan'], package: package.path);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(engineCall(), contains('--step-timeout 2h'));
  });

  for (final explicit in <List<String>>[
    ['--step-timeout', '30m'],
    ['--step-timeout=30m'],
    ['--timeout', '20m'],
    ['--timeout=20m'],
  ]) {
    test('an explicit ${explicit.join(' ')} wins over the default', () {
      final result = run(explicit);

      expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
      final call = engineCall();
      expect(call, contains(explicit.join(' ')));
      expect(call, isNot(contains('--step-timeout 2h')));
    });
  }

  test('a value that looks like --timeout does not suppress the default', () {
    final result = run(['--progress-file', '--timeout']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    final call = engineCall();
    expect(call, contains('--progress-file --timeout'));
    expect(call, contains('--step-timeout 2h'));
  });

  test(
    'a subcommand name is not dispatched: the main parser gets the ceiling',
    () {
      final result = run(['coverage', '--min', '100']);

      expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
      final call = engineCall();
      expect(call, contains('coverage --min 100'));
      expect(call, contains('--step-timeout 2h'));
    },
  );
}
