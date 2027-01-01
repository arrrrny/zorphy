import 'dart:io';

import 'package:test/test.dart';

/// Issue #1349 - the repository's `zuraffa_ci` contract.
///
/// The monorepo root declares the shared CI engine in `dev_dependencies`
/// (resolved from the hosted registry, never a path override) and the local
/// gate adapter enforces the `^1.5.7` pin through the canonical
/// `scripts/zci_engine.sh` guard.
void main() {
  final root = Directory.current.parent.path;

  String section(String yaml, String name) {
    final lines = yaml.split('\n');
    final start = lines.indexWhere((line) => line.trimRight() == '$name:');
    if (start < 0) return '';
    final collected = <String>[];
    for (var i = start + 1; i < lines.length; i++) {
      final line = lines[i];
      if (line.isNotEmpty && !line.startsWith(' ') && !line.startsWith('#')) {
        break;
      }
      collected.add(line);
    }
    return collected.join('\n');
  }

  test('root pubspec.yaml declares zuraffa_ci ^1.5.15 in dev_dependencies', () {
    final devDeps = section(
      File('$root/pubspec.yaml').readAsStringSync(),
      'dev_dependencies',
    );
    expect(devDeps, contains('zuraffa_ci: ^1.5.15'));
  });

  test('root pubspec.lock resolves zuraffa_ci hosted with no path leak', () {
    final lock = File('$root/pubspec.lock').readAsStringSync();
    final packages = lock.split('packages:').last.split('sdks:').first;
    final lines = packages.split('\n');
    final start = lines.indexWhere((line) => line.trim() == 'zuraffa_ci:');
    expect(start, isNot(-1), reason: 'zuraffa_ci is missing from pubspec.lock');

    final entry = <String>[];
    for (var i = start + 1; i < lines.length; i++) {
      final line = lines[i];
      if (line.startsWith('  ') && !line.startsWith('    ')) break;
      entry.add(line);
    }
    final block = entry.join('\n');
    expect(block, contains('source: hosted'));
    expect(block, isNot(contains('source: path')));
    expect(
      lock,
      isNot(contains('source: path')),
      reason: 'genuine acceptance: zero source: path leaks in pubspec.lock',
    );
  });

  test('scripts/local_ci.sh sources the canonical guard and pins ^1.5.7', () {
    final adapter = File('$root/scripts/local_ci.sh').readAsStringSync();
    expect(adapter, contains('scripts/zci_engine.sh'));
    expect(adapter, contains('zci_engine_guard || exit 2'));
    expect(adapter, contains('ZURAFFA_CI_VERSION:=^1.5.7'));
  });
}
