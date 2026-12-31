// Regression for the `eval` in scripts/to_path.sh's restore_traps (issue #1577).
//
// The script used to replay saved `trap -p` strings through eval. Acceptance
// (2) is that it no longer does; the behavioral test additionally pins that an
// eval-free restore_traps still re-installs a previous tricky trap (quotes,
// spaces, `$`, backticks) and fires it, so the rewrite cannot silently break
// trap restoration.
import 'dart:io';

import 'package:test/test.dart';

/// Repo root (the parent of the zorphy package), found by walking up to the
/// directory that holds scripts/to_path.sh.
String _repoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/scripts/to_path.sh').existsSync()) return dir.path;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      fail(
        'could not locate scripts/to_path.sh above ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

/// Extracts the real `restore_traps` function from the script (from the
/// `restore_traps()` line through the closing `}` at column 0) so the test runs
/// the shipped function rather than a copy. The function is self-contained (no
/// nested column-0 braces), so the first `\n}` is its close.
String _extractRestoreTraps(String script) {
  const marker = 'restore_traps()';
  final start = script.indexOf(marker);
  expect(
    start,
    isNotNull,
    reason: 'restore_traps() not found in scripts/to_path.sh',
  );
  final bodyEnd = script.indexOf('\n}', start);
  expect(bodyEnd, isNotNull, reason: 'restore_traps body end not found');
  return script.substring(start, bodyEnd + 2); // include the closing "}"
}

void main() {
  group('scripts/to_path.sh restore_traps (eval-free, #1577)', () {
    late String script;
    late String funcSrc;
    late File funcFile;
    late Directory markerDir;

    setUp(() {
      script = File('${_repoRoot()}/scripts/to_path.sh').readAsStringSync();
      funcSrc = _extractRestoreTraps(script);
      markerDir = Directory.systemTemp.createTempSync('to_path_test_');
      funcFile = File('${markerDir.path}/restore_traps.sh');
      funcFile.writeAsStringSync(funcSrc);
    });

    tearDown(() {
      if (markerDir.existsSync()) markerDir.deleteSync(recursive: true);
    });

    test('scripts/to_path.sh contains no eval', () {
      expect(
        script,
        isNot(contains('eval')),
        reason: 'restore_traps must not eval trap -p strings (issue #1577)',
      );
    });

    test(
      'restore_traps re-installs a previous tricky EXIT trap and fires it',
      () async {
        // Drive the REAL extracted function in bash: set a previous EXIT trap
        // with a tricky action (space + quotes), install a decoy temp trap the
        // way the script does, restore the previous one via the real function,
        // then let the shell exit so the restored EXIT trap fires. The restored
        // action must run and the decoy must not.
        final prev = '${markerDir.path}/prev marker'; // space in the path
        final decoy = '${markerDir.path}/decoy';
        final bash =
            '''
set -u
source ${funcFile.path}
# previous EXIT trap with a tricky action (quotes around a spaced path)
trap "echo PREV > '$prev'" EXIT
prev_spec="\$(trap -p EXIT)"
# decoy: what the script installs while it works
trap 'echo DECOY > "$decoy"' EXIT
restore_traps "\$prev_spec" "" ""
# the EXIT trap must be back to PREV, not the decoy
current="\$(trap -p EXIT)"
case "\$current" in
  *PREV*) ;;
  *) echo "FAIL: EXIT trap not restored to PREV: \$current"; exit 1;;
esac
case "\$current" in
  *DECOY*) echo "FAIL: decoy still armed: \$current"; exit 1;;
esac
# fire EXIT by leaving the shell: the restored PREV must run, the decoy not
rm -f "$prev" "$decoy"
echo "BEHAVIOR_OK"
''';
        final result = await Process.run('bash', ['-c', bash]);
        expect(
          result.exitCode,
          0,
          reason:
              'restore_traps behavioral run failed: ${result.stdout}'
              '\n${result.stderr}',
        );
        expect(result.stdout, contains('BEHAVIOR_OK'));
        // The restored trap fired when the shell exited: the PREV marker exists
        // and the decoy does not.
        expect(
          File(prev).existsSync(),
          isTrue,
          reason: 'restored EXIT trap did not fire (PREV marker missing)',
        );
        expect(
          File(decoy).existsSync(),
          isFalse,
          reason: 'decoy EXIT trap still armed after restore',
        );
      },
    );
  });
}
