import 'dart:io';

import 'package:test/test.dart';

/// `scripts/test_slices.sh` - bounded `dart test` slices (issue #1288).
///
/// One 12-file `dart test -j 2` slice was killed at the agent harness's 600s
/// step cap on a shared host, while every file passed in a narrower
/// invocation. The cap belongs to the harness, not this repository, so the
/// durable in-repo rule is to never hand one command a wide slice: the script
/// groups the requested tests by area, chunks each area, and runs every chunk
/// as its own `dart test` call.
///
/// Every case runs the real script against a fake `dart` on PATH, so the
/// grouping under test is the script's, not a re-implementation of it.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/test_slices.sh',
  );

  late Directory tmp;
  late File dartLog;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('test_slices_');
    Directory('${tmp.path}/bin').createSync();
    Directory('${tmp.path}/repo/scripts').createSync(recursive: true);
    script.copySync('${tmp.path}/repo/scripts/test_slices.sh');
    for (final dir in <String>[
      'zorphy/test/emission',
      'zorphy/test/parser',
      'zorphy/test/runtime',
    ]) {
      Directory('${tmp.path}/repo/$dir').createSync(recursive: true);
    }
    for (var i = 0; i < 8; i++) {
      File('${tmp.path}/repo/zorphy/test/emission/e${i}_test.dart')
          .writeAsStringSync('');
    }
    for (final name in <String>['p1', 'p2']) {
      File('${tmp.path}/repo/zorphy/test/parser/${name}_test.dart')
          .writeAsStringSync('');
    }
    File('${tmp.path}/repo/zorphy/test/runtime/r1_test.dart')
        .writeAsStringSync('');
    File('${tmp.path}/repo/zorphy/test/canonical_json_test.dart')
        .writeAsStringSync('');
    dartLog = File('${tmp.path}/dart.log');
    final dart = File('${tmp.path}/bin/dart')
      ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DART_LOG"
count=0
[ -f "$DART_LOG.count" ] && count="$(cat "$DART_LOG.count")"
count=$((count + 1))
printf '%s' "$count" > "$DART_LOG.count"
if [ -n "${DART_FAIL_FIRST:-}" ] && [ "$count" -eq 1 ]; then
  exit 3
fi
exit "${DART_EXIT:-0}"
''');
    Process.runSync('chmod', ['+x', dart.path]);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  ProcessResult run(
    List<String> args, {
    String dartExit = '0',
    bool failFirst = false,
  }) {
    return Process.runSync(
      'bash',
      ['${tmp.path}/repo/scripts/test_slices.sh', ...args],
      environment: {
        'PATH': '${tmp.path}/bin:${Platform.environment['PATH']}',
        'DART_LOG': dartLog.path,
        'DART_EXIT': dartExit,
        'DART_FAIL_FIRST': failFirst ? '1' : '',
        'HOME': tmp.path,
      },
    );
  }

  List<String> calls() =>
      dartLog.existsSync() ? dartLog.readAsLinesSync() : <String>[];

  test('groups by area and chunks an area at the 6-file default', () {
    final result = run([
      'test/emission',
      'test/parser',
      'test/runtime',
      'test/canonical_json_test.dart',
    ]);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(calls(), [
      'test -j 2 test/canonical_json_test.dart',
      'test -j 2 test/emission/e0_test.dart test/emission/e1_test.dart '
          'test/emission/e2_test.dart test/emission/e3_test.dart '
          'test/emission/e4_test.dart test/emission/e5_test.dart',
      'test -j 2 test/emission/e6_test.dart test/emission/e7_test.dart',
      'test -j 2 test/parser/p1_test.dart test/parser/p2_test.dart',
      'test -j 2 test/runtime/r1_test.dart',
    ]);
  });

  test('--max-files overrides the chunk width', () {
    final result = run(['--max-files', '3', 'test/emission']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(calls(), [
      'test -j 2 test/emission/e0_test.dart test/emission/e1_test.dart '
          'test/emission/e2_test.dart',
      'test -j 2 test/emission/e3_test.dart test/emission/e4_test.dart '
          'test/emission/e5_test.dart',
      'test -j 2 test/emission/e6_test.dart test/emission/e7_test.dart',
    ]);
  });

  test('a directory expands recursively to its *_test.dart files', () {
    Directory('${tmp.path}/repo/zorphy/test/parser/nested').createSync();
    File('${tmp.path}/repo/zorphy/test/parser/nested/deep_test.dart')
        .writeAsStringSync('');

    final result = run(['test/parser']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(calls(), [
      'test -j 2 test/parser/nested/deep_test.dart test/parser/p1_test.dart '
          'test/parser/p2_test.dart',
    ]);
  });

  test('the same file under two spellings runs once', () {
    final result = run(['test/parser', './test/parser/p1_test.dart']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(calls(), [
      'test -j 2 test/parser/p1_test.dart test/parser/p2_test.dart',
    ]);
  });

  test('a path resolving outside the package is rejected', () {
    Directory('${tmp.path}/repo/other').createSync();
    File('${tmp.path}/repo/other/o_test.dart').writeAsStringSync('');

    final result = run(['test/../../other/o_test.dart']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('outside the package'));
    expect(calls(), isEmpty);
  });

  test('an explicit non-test file is rejected', () {
    File('${tmp.path}/repo/zorphy/lib/helper.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('');

    final result = run(['lib/helper.dart']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('not a *_test.dart file'));
    expect(calls(), isEmpty);
  });

  test('--dry-run prints the slices and runs nothing', () {
    final result = run(['--dry-run', 'test/parser', 'test/runtime']);

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(calls(), isEmpty);
    expect(
      result.stdout,
      contains(
        'dart test -j 2 test/parser/p1_test.dart '
        'test/parser/p2_test.dart',
      ),
    );
    expect(result.stdout, contains('dart test -j 2 test/runtime/r1_test.dart'));
  });

  test('stops at the first failing slice and forwards its exit code', () {
    final result = run(['test/parser', 'test/runtime'], dartExit: '3');

    expect(result.exitCode, 3);
    expect(calls(), [
      'test -j 2 test/parser/p1_test.dart test/parser/p2_test.dart',
    ]);
  });

  test('--keep-going runs every slice and still exits non-zero', () {
    final result = run([
      '--keep-going',
      'test/parser',
      'test/runtime',
    ], dartExit: '3');

    expect(result.exitCode, 3);
    expect(calls(), [
      'test -j 2 test/parser/p1_test.dart test/parser/p2_test.dart',
      'test -j 2 test/runtime/r1_test.dart',
    ]);
  });

  test('--keep-going keeps an earlier failure when a later slice passes', () {
    final result = run([
      '--keep-going',
      'test/parser',
      'test/runtime',
    ], failFirst: true);

    expect(result.exitCode, 3);
    expect(calls(), [
      'test -j 2 test/parser/p1_test.dart test/parser/p2_test.dart',
      'test -j 2 test/runtime/r1_test.dart',
    ]);
  });

  test('an unmatched path is an error before anything runs', () {
    final result = run(['test/does_not_exist']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('test/does_not_exist'));
    expect(calls(), isEmpty);
  });

  test('no test paths is a usage error', () {
    final result = run([]);

    expect(result.exitCode, 2);
    expect(calls(), isEmpty);
  });
}
