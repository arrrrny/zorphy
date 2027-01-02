import 'dart:io';

import 'package:test/test.dart';

/// `scripts/gate_detached.sh` - launch the merge gate outside the agent step
/// cap (issue #1279).
///
/// The merge gate runs for hours while an agent shell step is capped at 120s
/// on the shared hosts, so one bounded tool call killed a healthy gate (exit
/// 143) whose own budget was 10800s. The cap belongs to the harness, not this
/// repository; the script starts the gate in its own session under
/// `zci run --status ... --log ...` and returns as soon as the status document
/// exists, so the caller polls `zci status --status-file` instead of holding
/// the call open.
///
/// Every case runs the real script against a fake `dart` on PATH, so the
/// command under test is the script's, not a re-implementation of it.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/gate_detached.sh',
  );
  final hasTimeout =
      Process.runSync('sh', ['-c', 'command -v timeout']).exitCode == 0;

  late Directory tmp;
  late File dartLog;
  late File setsidLog;
  late File status;
  late File log;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('gate_detached_');
    Directory('${tmp.path}/bin').createSync();
    Directory('${tmp.path}/repo/scripts').createSync(recursive: true);
    script.copySync('${tmp.path}/repo/scripts/gate_detached.sh');
    File('${tmp.path}/repo/scripts/local_ci.sh').writeAsStringSync('''
#!/usr/bin/env bash
# gate-timeout: 1234
exit 0
''');
    status = File('${tmp.path}/run/status.json');
    log = File('${tmp.path}/run/gate.log');
    dartLog = File('${tmp.path}/dart.log');
    setsidLog = File('${tmp.path}/setsid.log');
    final dart = File('${tmp.path}/bin/dart')
      ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DART_LOG"
if [ -n "${ZURAFFA_CI_PACKAGE:-}" ]; then
  printf 'env ZURAFFA_CI_PACKAGE=%s\n' "$ZURAFFA_CI_PACKAGE" >> "$DART_LOG"
fi
case " $* " in
  *" run --help "*)
    if [ -n "${DART_HELP_SLEEP:-}" ]; then sleep "$DART_HELP_SLEEP"; fi
    if [ -z "${DART_HELP_NO_STATUS:-}" ]; then
      printf '    --status  Write the status document here.\n'
    fi ;;
esac
if [ -n "${DART_NO_STATUS:-}" ]; then
  printf '%s\n' "$$" > "$DART_LOG.pid"
  if [ -n "${DART_NO_STATUS_SLEEP:-}" ]; then sleep "$DART_NO_STATUS_SLEEP"; fi
  exit 0
fi
prev=""
for arg in "$@"; do
  if [ "$prev" = "--status" ]; then
    printf '{"pid":4242,"verdict":"aliveProgressing"}\n' > "$arg"
  fi
  prev="$arg"
done
exit 0
''');
    final setsid = File('${tmp.path}/bin/setsid')
      ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SETSID_LOG"
exec "$@"
''');
    Process.runSync('chmod', ['+x', dart.path, setsid.path]);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  ProcessResult run(
    List<String> args, {
    bool noStatus = false,
    String? noStatusSleep,
    String? helpSleep,
    bool helpNoStatus = false,
    String? prepTimeout,
    String? cwd,
    Map<String, String> environment = const {},
  }) {
    return Process.runSync(
      'bash',
      ['${tmp.path}/repo/scripts/gate_detached.sh', ...args],
      workingDirectory: cwd,
      environment: {
        'PATH': '${tmp.path}/bin:${Platform.environment['PATH']}',
        'DART_LOG': dartLog.path,
        'SETSID_LOG': setsidLog.path,
        'DART_NO_STATUS': noStatus ? '1' : '',
        'ZURAFFA_CI_PACKAGE': '',
        'HOME': tmp.path,
        'TMPDIR': tmp.path,
        'DART_NO_STATUS_SLEEP': ?noStatusSleep,
        'DART_HELP_SLEEP': ?helpSleep,
        if (helpNoStatus) 'DART_HELP_NO_STATUS': '1',
        'GATE_DETACHED_PREP_TIMEOUT': ?prepTimeout,
        ...environment,
      },
    );
  }

  List<String> calls() =>
      dartLog.existsSync() ? dartLog.readAsLinesSync() : <String>[];

  List<String> launches() =>
      calls().where((call) => call.contains(' run --cwd ')).toList();

  List<String> setsidCalls() =>
      setsidLog.existsSync() ? setsidLog.readAsLinesSync() : <String>[];

  test('launches the gate detached and publishes the status document', () {
    final result = run([
      '--status',
      status.path,
      '--log',
      log.path,
      '--',
      '--job',
      'test',
    ]);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(status.existsSync(), isTrue);
    expect(status.readAsStringSync(), contains('"pid":4242'));
    expect(result.stdout, contains('gate detached (pid 4242)'));
    expect(result.stdout, contains('poll:'));
    expect(launches(), hasLength(1));
    final launch = launches().single;
    expect(launch, contains('zuraffa_ci:zci run --cwd ${tmp.path}/repo'));
    expect(launch, contains('--status ${status.path}'));
    expect(launch, contains('--log ${log.path}'));
    expect(launch, contains('--heartbeat-seconds 15'));
    expect(launch, contains('--max-seconds 1234'));
    expect(launch, contains('-- ./scripts/local_ci.sh --job test'));
  });

  test('launches the gate in its own session (through setsid)', () {
    final result = run(['--status', status.path, '--log', log.path]);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(setsidCalls(), hasLength(1));
    expect(setsidCalls().single, contains('zuraffa_ci:zci run --cwd'));
  });

  test('a stale status document does not pass for a fresh launch', () {
    status.parent.createSync(recursive: true);
    status.writeAsStringSync('{"pid":999999999,"verdict":"done"}');

    final result = run(['--status', status.path, '--log', log.path]);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(status.readAsStringSync(), contains('"pid":4242'));
    expect(result.stdout, contains('gate detached (pid 4242)'));
  });

  test('a status document owned by a running gate is refused', () {
    status.parent.createSync(recursive: true);
    final pid = int.parse(
      (Process.runSync('sh', [
                r'-c',
                r'sleep 30 >/dev/null 2>&1 & echo $!',
              ]).stdout
              as String)
          .trim(),
    );
    addTearDown(() => Process.killPid(pid));
    status.writeAsStringSync('{"pid":$pid,"verdict":"aliveProgressing"}');

    final result = run(['--status', status.path, '--log', log.path]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('belongs to running pid $pid'));
    expect(status.readAsStringSync(), contains('"pid":$pid'));
    expect(launches(), isEmpty);
  });

  test('--dry-run prints the launch and starts no gate', () {
    final result = run(['--dry-run', '--', '--job', 'test']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(launches(), isEmpty);
    expect(result.stdout, contains('--max-seconds 1234'));
    expect(result.stdout, contains('./scripts/local_ci.sh --job test'));
    expect(result.stdout, contains('poll:'));
    expect(result.stdout, contains('status: '));
  });

  test('--dry-run does not activate the engine', () {
    final result = run(['--dry-run'], helpNoStatus: true);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stderr, contains('dry run: would activate'));
    expect(calls().where((call) => call.contains('global activate')), isEmpty);
    expect(result.stdout, contains('launch:'));
  });

  test('--budget overrides the declared gate ceiling', () {
    final result = run(['--dry-run', '--budget', '99']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stdout, contains('--max-seconds 99'));
  });

  test('the gate budget keeps the number before trailing text', () {
    File('${tmp.path}/repo/scripts/local_ci.sh').writeAsStringSync('''
#!/usr/bin/env bash
# gate-timeout: 4321  # 72 minutes
exit 0
''');

    final result = run(['--dry-run']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(result.stdout, contains('--max-seconds 4321'));
  });

  test('an explicit package checkout is the engine and is passed absolute', () {
    final pkg = Directory('${tmp.path}/zuraffa_ci')..createSync();
    File('${pkg.path}/pubspec.yaml').writeAsStringSync('name: zuraffa_ci\n');
    Directory('${pkg.path}/bin').createSync();
    File('${pkg.path}/bin/zci.dart').writeAsStringSync('void main() {}\n');
    Directory('${tmp.path}/repo/sub').createSync();

    final result = run(
      ['--status', status.path, '--log', log.path],
      cwd: '${tmp.path}/repo/sub',
      environment: {'ZURAFFA_CI_PACKAGE': '../../zuraffa_ci'},
    );

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    // The gate resolves the checkout, so the expectation must too: on macOS
    // the system temp dir is `/var/...`, a symlink to `/private/var/...`, and
    // comparing the unresolved spelling fails on the host, not in the gate.
    final resolved = Directory(pkg.path).resolveSymbolicLinksSync();
    expect(launches().single, contains('run $resolved/bin/zci.dart run --cwd'));
    expect(
      calls(),
      contains('env ZURAFFA_CI_PACKAGE=$resolved'),
      reason: 'the gate must inherit the normalized checkout path',
    );
  });

  test('no status document after --start-timeout is a failed launch', () {
    final result = run([
      // #1751: the detached launch is a setsid → nohup → bash → engine chain;
      // 1s is not enough for it to reach the fake engine on a loaded host,
      // so the launch was cancelled before any call was recorded. The verdict
      // under test (no status document ⇒ failed launch) is timeout-independent.
      '--start-timeout',
      '10',
      '--status',
      status.path,
      '--log',
      log.path,
    ], noStatus: true);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('no status document'));
    expect(result.stderr, contains(status.path));
    expect(launches(), hasLength(1));
  });

  test('a start timeout cancels the pending launch', () {
    final result = run(
      ['--start-timeout', '1', '--status', status.path, '--log', log.path],
      noStatus: true,
      noStatusSleep: '5',
    );

    expect(result.exitCode, 1);
    expect(result.stderr, contains('the launch was cancelled'));
    expect(File('${status.path}.launch-pid').existsSync(), isFalse);
  });

  test('engine preparation is bounded by GATE_DETACHED_PREP_TIMEOUT', () {
    final result = run(['--dry-run'], helpSleep: '30', prepTimeout: '1');

    expect(result.exitCode, 2);
    expect(result.stderr, contains('engine preparation timed out'));
  }, skip: hasTimeout ? false : 'requires timeout(1)');

  test('an unknown option is a usage error', () {
    final result = run(['--nope']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('unknown option'));
  });

  test('gate flags before -- are rejected, not silently swallowed', () {
    final result = run(['--job', 'test']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('gate flags go after --'));
    expect(launches(), isEmpty);
  });

  test('--status without a value is a usage error', () {
    final result = run(['--status']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('--status needs a value'));
  });

  test('--heartbeat-seconds rejects a non-number', () {
    final result = run(['--heartbeat-seconds', 'soon']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('--heartbeat-seconds must be a positive'));
  });
}
