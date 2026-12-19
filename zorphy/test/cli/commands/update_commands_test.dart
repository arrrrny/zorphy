import 'dart:async';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/update_commands.dart';
import 'package:zorphy/src/cli/services/version_checker.dart';

/// Runs [SelfUpdateCommand] over [checker] and captures its `print`ed output.
Future<(int?, String)> _run(
  SelfUpdateCommand command,
  List<String> args,
) async {
  final buffer = StringBuffer();
  final runner = CommandRunner<int>('zorphy_cli', '')..addCommand(command);
  final code = await runZoned(
    () => runner.run(args),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => buffer.writeln(line),
    ),
  );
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
  test('--check reports an available update and exits 0', () async {
    final (code, output) = await _run(
      SelfUpdateCommand(checker: _checker(latest: '2.0.0')),
      ['self-update', '--check'],
    );
    expect(code, 0);
    expect(output, contains('Latest version:   2.0.0'));
    expect(output, contains('A newer version is available!'));
  });

  test('an up-to-date CLI exits 0', () async {
    final (code, output) = await _run(
      SelfUpdateCommand(checker: _checker(latest: '1.0.0')),
      ['self-update'],
    );
    expect(code, 0);
    expect(output, contains('CLI is up to date.'));
  });

  test('an unreadable latest version exits 1', () async {
    final (code, _) = await _run(SelfUpdateCommand(checker: _checker()), [
      'self-update',
    ]);
    expect(code, 1);
  });

  test('--json with an unreadable latest version exits 1', () async {
    final (code, output) = await _run(SelfUpdateCommand(checker: _checker()), [
      'self-update',
      '--json',
    ]);
    expect(code, 1);
    expect(output, contains('"latestVersion": null'));
  });

  test('a successful update exits 0', () async {
    final (code, output) = await _run(
      SelfUpdateCommand(checker: _checker(latest: '2.0.0')),
      ['self-update'],
    );
    expect(code, 0);
    expect(output, contains('Updated and verified'));
  });

  test('a failed update exits 1', () async {
    final (code, _) = await _run(
      SelfUpdateCommand(checker: _checker(latest: '2.0.0', activateExit: 1)),
      ['self-update'],
    );
    expect(code, 1);
  });

  test('--json with a failed update exits 1', () async {
    final (code, output) = await _run(
      SelfUpdateCommand(checker: _checker(latest: '2.0.0', activateExit: 1)),
      ['self-update', '--json'],
    );
    expect(code, 1);
    expect(output, contains('"success": false'));
  });

  test('--json with a successful update exits 0', () async {
    final (code, output) = await _run(
      SelfUpdateCommand(checker: _checker(latest: '2.0.0')),
      ['self-update', '--json'],
    );
    expect(code, 0);
    expect(output, contains('"updateAvailable": true'));
  });
}
