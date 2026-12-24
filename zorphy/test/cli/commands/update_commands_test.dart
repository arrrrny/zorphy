import 'dart:io' show ProcessResult, stdout;

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/update_commands.dart';
import 'package:zorphy/src/cli/services/version_checker.dart';

/// Runs `self-update` with [checker] over an injected output sink and returns
/// the exit code and everything the command wrote to it.
Future<(int?, String)> _run(VersionChecker? checker, List<String> args) async {
  final buffer = StringBuffer();
  final runner = CommandRunner<int>('zorphy_cli', '')
    ..addCommand(SelfUpdateCommand(checker: checker, output: buffer));
  final code = await runner.run(args);
  return (code, buffer.toString());
}

VersionChecker _checker({
  String current = '1.0.0',
  String? latest,
  int activateExit = 0,
}) => VersionChecker(
  currentVersion: current,
  fetchJson: (url, {timeout}) async =>
      latest == null ? '{}' : '{"latest": {"version": "$latest"}}',
  processRunner: (executable, args) async =>
      ProcessResult(0, activateExit, '', ''),
);

void main() {
  test('defaults to stdout when no sink is injected', () {
    expect(SelfUpdateCommand().out, same(stdout));
  });

  test('--check reports an available update and exits 0', () async {
    final (code, output) = await _run(_checker(latest: '2.0.0'), [
      'self-update',
      '--check',
    ]);
    expect(code, 0);
    expect(output, contains('Latest version:   2.0.0'));
    expect(output, contains('A newer version is available!'));
  });

  test('an up-to-date CLI exits 0', () async {
    final (code, output) = await _run(_checker(latest: '1.0.0'), [
      'self-update',
    ]);
    expect(code, 0);
    expect(output, contains('CLI is up to date.'));
  });

  test('an unreadable latest version exits 1', () async {
    final (code, _) = await _run(_checker(), ['self-update']);
    expect(code, 1);
  });

  test('--json with an unreadable latest version exits 1', () async {
    final (code, output) = await _run(_checker(), ['self-update', '--json']);
    expect(code, 1);
    expect(output, contains('"latestVersion": null'));
  });

  test('a successful update exits 0', () async {
    final (code, output) = await _run(_checker(latest: '2.0.0'), [
      'self-update',
    ]);
    expect(code, 0);
    expect(output, contains('Updated and verified'));
  });

  test('a failed update exits 1', () async {
    final (code, _) = await _run(_checker(latest: '2.0.0', activateExit: 1), [
      'self-update',
    ]);
    expect(code, 1);
  });

  test('--json with a failed update exits 1', () async {
    final (code, output) = await _run(
      _checker(latest: '2.0.0', activateExit: 1),
      ['self-update', '--json'],
    );
    expect(code, 1);
    expect(output, contains('"success": false'));
  });

  test('--json with a successful update exits 0', () async {
    final (code, output) = await _run(_checker(latest: '2.0.0'), [
      'self-update',
      '--json',
    ]);
    expect(code, 0);
    expect(output, contains('"updateAvailable": true'));
  });

  test('--json --check with an available update does not perform the update', () async {
    final (code, output) = await _run(_checker(latest: '2.0.0'), [
      'self-update',
      '--json',
      '--check',
    ]);
    expect(code, 0);
    expect(output, contains('"updateAvailable": true'));
    // Line 55 `!checkOnly && updateAvailable` mutated to `||` would perform
    // the update and add the nested 'success' field; the guarded path must not.
    expect(output, isNot(contains('"success"')));
  });

  test('--json successful update includes the new version', () async {
    final (code, output) = await _run(_checker(latest: '2.0.0'), [
      'self-update',
      '--json',
    ]);
    expect(code, 0);
    // Line 60 `newVersion != null` mutated to `== null` would omit the key
    // when newVersion is present (it is the empty string here, still non-null).
    expect(output, contains('"newVersion"'));
  });

  test('--check with an available update says to re-run without --check and does not update', () async {
    final (code, output) = await _run(_checker(latest: '2.0.0'), [
      'self-update',
      '--check',
    ]);
    expect(code, 0);
    expect(output, contains('Run without --check to perform the update.'));
    // Line 83 `checkOnly || !updateAvailable` mutated to `&&` would skip the
    // hint and fall through to the update path ("Updating...").
    expect(output, isNot(contains('Updating...')));
  });

  test(
    '--check when up to date does not suggest running without --check',
    () async {
      final (code, output) = await _run(_checker(latest: '1.0.0'), [
        'self-update',
        '--check',
      ]);
      expect(code, 0);
      // Line 84 `checkOnly && updateAvailable` mutated to `||` would print the
      // hint even though no update is available.
      expect(
        output,
        isNot(contains('Run without --check to perform the update.')),
      );
    },
  );
}
