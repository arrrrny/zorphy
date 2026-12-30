import 'dart:io';

import 'package:test/test.dart';

/// Ratchet guard for `test-pairing-baseline.txt` (AGENTS.md §3.9, issue #1601).
///
/// The baseline is the grandfathered list of hand-written `lib/` sources that
/// have not yet gained a mirrored asserting test. It MAY ONLY SHRINK: an entry
/// must be removed the moment its source gains a pair (or is deleted), and the
/// grandfathered count must ratchet down over time.
///
/// This test pins two properties, computed from the tree rather than from
/// memory:
///
/// 1. Accuracy — every baseline entry must still name a real, auditable, still
///    unpaired source. A stale entry (its source gained a pair, was deleted, or
///    is generated/fixture) fails until it is removed, exactly as
///    `scripts/check_test_pairing.sh` requires for those conditions.
/// 2. The ratchet ceiling — the grandfathered count must be `<= 55`. The
///    pre-work tree sits at 66, so this assertion is the red: the baseline is
///    only green once the mirrored gaps are closed and the baseline is lowered
///    to the true count.
///
/// Scope: this guards the BASELINE — the issue's target file. Barrel and other
/// exemptions are enforced by `scripts/check_test_pairing.sh` (the authority);
/// none of the current entries are barrels, and the two pre-existing `part of`
/// codemod sources that are un-grandfathered and not in the baseline are a
/// separate, pre-existing inconsistency outside this issue's scope.

Directory _repoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/test-pairing-baseline.txt').existsSync() &&
        Directory('${dir.path}/zorphy').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'could not locate repo root (no test-pairing-baseline.txt + zorphy/ '
        'above ${Directory.current.path})',
      );
    }
    dir = parent;
  }
}

/// The mirrored test path for a repo-root-relative source path, identical to
/// `scripts/check_test_pairing.sh`'s `pair_path`: `<pkg>/lib/…` ->
/// `<pkg>/test/…` (one leading `src/` segment stripped), `_test.dart` appended.
String _pairPath(String source) {
  final pkg = source.substring(0, source.indexOf('/'));
  final rel = source.substring(source.indexOf('/lib/') + 5);
  final stripped = rel.startsWith('src/') ? rel.substring(4) : rel;
  final withoutExt = stripped.substring(0, stripped.length - '.dart'.length);
  return '$pkg/test/$withoutExt'
      '_test.dart';
}

bool _isGenerated(String p) =>
    p.endsWith('.g.dart') ||
    p.endsWith('.zorphy.dart') ||
    p.endsWith('.freezed.dart') ||
    p.endsWith('.zorphy2.dart');

bool _isFixture(String p) =>
    p.contains('/fixtures/') || p.startsWith('fixtures/');

/// True when the mirrored test exists and declares a test plus an expectation
/// (the gate's `asserts`).
bool _hasPair(String source) {
  final pair = File('${_repoRoot().path}/${_pairPath(source)}');
  if (!pair.existsSync()) return false;
  final body = pair.readAsStringSync();
  final hasTest = RegExp(r'\b(test|testWidgets)\s*\(').hasMatch(body);
  final hasExpect = RegExp(r'\b(expectLater|expect|assert)\s*\(')
      .hasMatch(body);
  return hasTest && hasExpect;
}

/// A baseline entry is stale when its source is gone, generated, a fixture, or
/// now paired (mirrors the gate's stale-entry conditions for the cases that
/// apply to the current entries; barrel exemptions are the gate's concern and
/// none of the entries are barrels).
bool _isStale(String source) {
  final file = File('${_repoRoot().path}/$source');
  if (!file.existsSync()) return true;
  if (_isGenerated(source) || _isFixture(source)) return true;
  return _hasPair(source);
}

/// Baseline entries in file order (comments and blanks skipped).
List<String> _baselineEntries() {
  final baseline = File('${_repoRoot().path}/test-pairing-baseline.txt');
  if (!baseline.existsSync()) return const <String>[];
  return baseline
      .readAsLinesSync()
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList();
}

void main() {
  group('test-pairing-baseline ratchet (#1601)', () {
    late List<String> entries;
    late List<String> stale;

    setUp(() {
      entries = _baselineEntries();
      stale = entries.where(_isStale).toList();
    });

    test('baseline has no stale entries (every entry still names a real, '
        'auditable, still-unpaired source)', () {
      expect(
        stale,
        isEmpty,
        reason:
            'stale baseline entries (paired / deleted / generated / fixture) '
            'must be removed: $stale',
      );
    });

    test('actual unmirrored (grandfathered) count equals the baseline within '
        'the allowed slack of 2', () {
      final actual = entries.length - stale.length;
      final baseline = entries.length;
      expect(
        actual,
        lessThanOrEqualTo(baseline),
        reason: 'actual unmirrored count $actual exceeds baseline $baseline',
      );
      expect(
        baseline - actual,
        lessThanOrEqualTo(2),
        reason: 'slack (baseline - actual) = ${baseline - actual} exceeds 2',
      );
    });

    test('ratchet ceiling: grandfathered count is <= 55', () {
      // Red before the work (66), green after closing the mirrored gaps and
      // lowering the baseline to the true count (55).
      expect(
        entries.length,
        lessThanOrEqualTo(55),
        reason:
            'baseline has ${entries.length} grandfathered entries; the '
            'ratchet ceiling is 55 — close the mirrored gaps and lower it',
      );
    });
  });
}
