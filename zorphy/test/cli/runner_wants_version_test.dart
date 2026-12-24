// Fast, in-memory tests for the pure `wantsVersion` predicate in
// lib/src/cli/runner.dart — no process spawns. Kept in its own file so the
// mutation ladder can grade runner.dart cheaply: runner_test.dart's
// runZorphyCli cases spawn subprocesses and are too costly per mutant (see
// mutation-scope.xml), but these wantsVersion cases are direct calls.
//
// The L54 `startsWith('-')` prefix mutant ('-' -> '+') is killed by a
// '+' prefixed non-flag placed before a version flag: the original guard
// returns false at that argument, the mutant skips it and reports the
// version.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/runner.dart';

void main() {
  group('wantsVersion', () {
    test('a bare -v or --version asks for the version', () {
      expect(wantsVersion(['-v']), isTrue);
      expect(wantsVersion(['--version']), isTrue);
    });

    test('a leading version flag before a subcommand asks for the version', () {
      expect(wantsVersion(['--version', 'create']), isTrue);
      expect(wantsVersion(['-v', 'create', '--name', 'X']), isTrue);
    });

    test('a version flag after a subcommand belongs to the subcommand', () {
      expect(wantsVersion(['create', '-v']), isFalse);
      expect(wantsVersion(['create', '--name', 'X', '--version']), isFalse);
    });

    test('a version flag after -- is not global', () {
      expect(wantsVersion(['--', '-v']), isFalse);
      expect(wantsVersion(['create', '--', '-v']), isFalse);
    });

    test('no flag at all is not a version request', () {
      expect(wantsVersion([]), isFalse);
      expect(wantsVersion(['create', '--name', 'X']), isFalse);
    });

    test('a + prefixed non-flag before a version flag is not global (L54)', () {
      expect(wantsVersion(['+note', '-v']), isFalse);
      expect(wantsVersion(['+note', '--version']), isFalse);
    });
  });
}
