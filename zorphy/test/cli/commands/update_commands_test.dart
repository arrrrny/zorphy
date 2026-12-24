import 'dart:convert';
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

  group('surviving mutants', () {
    test('--json --check with an update available omits the update block (L55)',
        () async {
      final (code, output) = await _run(
        _checker(latest: '2.0.0'),
        ['self-update', '--check', '--json'],
      );
      expect(code, 0);
      final decoded = jsonDecode(output) as Map<String, dynamic>;
      expect(decoded['updateAvailable'], isTrue);
      expect(
        decoded.containsKey('update'),
        isFalse,
        reason: 'checkOnly must not perform the update; the || mutant would add the update block',
      );
    });

    test('--check with an update available prints the hint and does not update (L83/L84-if)',
        () async {
      final (code, output) = await _run(
        _checker(latest: '2.0.0'),
        ['self-update', '--check'],
      );
      expect(code, 0);
      expect(output, contains('Run without --check to perform the update.'));
      expect(
        output,
        isNot(contains('Updating...')),
        reason: '--check must not perform the update; the && mutant would fall through and update',
      );
    });

    test('--check on an up-to-date CLI does not print the update hint (L84-and)',
        () async {
      final (code, output) = await _run(
        _checker(latest: '1.0.0'),
        ['self-update', '--check'],
      );
      expect(code, 0);
      expect(
        output,
        isNot(contains('Run without --check to perform the update.')),
        reason: 'no update is available, so the hint must not print; the || mutant would print it',
      );
    });

    test('--json successful update includes the newVersion (L60)', () async {
      final (code, output) = await _run(
        _checker(latest: '2.0.0'),
        ['self-update', '--json'],
      );
      expect(code, 0);
      final decoded = jsonDecode(output) as Map<String, dynamic>;
      final update = decoded['update'] as Map<String, dynamic>;
      expect(
        update['newVersion'],
        isA<String>(),
        reason: 'a successful update must serialize newVersion; the == null mutant omits it',
      );
    });
  });
}