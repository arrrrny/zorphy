import 'dart:io';

import 'package:test/test.dart';

/// `scripts/mutation_swept_ledger.py` — the record of which scoped files have
/// been graded.
///
/// A scope promotion changes the manifest, not a source, so the push twin that
/// grades one push's changed sources grades nothing for it; when the next merge
/// cancels that push run, the promoted file is never graded at all while the
/// manifest claims it is. #982 promoted `project_validator.dart`, #983 landed
/// seconds later and cancelled its run, and master has since swept "no scoped
/// file" twice for ranges that contained no source change.
///
/// The ledger is that missing state, and this suite pins the three answers the
/// ratchet needs from it: WHICH scoped files are ungraded, WHICH of those go
/// into this pass's batch, and WHAT a graded file may be recorded as.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/mutation_swept_ledger.py',
  );

  late Directory work;

  setUp(() {
    work = Directory.systemTemp.createTempSync('mutation-swept-ledger-');
  });

  tearDown(() {
    if (work.existsSync()) work.deleteSync(recursive: true);
  });

  /// Writes a manifest under `work`, returning its path.
  String manifest(String package, List<String> entries) {
    final directory = Directory('${work.path}/$package')..createSync();
    final file = File('${directory.path}/mutation-scope.xml');
    file.writeAsStringSync(
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<mutations version="1.2">\n'
      '  <files>\n'
      '${entries.map((entry) => '    <file>$entry</file>\n').join()}'
      '  </files>\n'
      '  <commands>\n'
      '    <command group="test">true</command>\n'
      '  </commands>\n'
      '</mutations>\n',
    );
    return file.path;
  }

  String ledger(List<String> rows) {
    final file = File('${work.path}/mutation-swept.txt');
    file.writeAsStringSync(
      '# a comment\n${rows.map((row) => '$row\n').join()}',
    );
    return file.path;
  }

  /// Runs the tool and returns (exitCode, stdout, stderr).
  (int, String, String) run(List<String> arguments) {
    final result = Process.runSync('python3', [script.path, ...arguments]);
    return (result.exitCode, result.stdout as String, result.stderr as String);
  }

  group('missing', () {
    test('names a scoped file the ledger does not, and nothing else', () {
      final scope = manifest('zorphy', ['lib/src/a.dart', 'lib/src/b.dart']);
      final record = ledger(['zorphy/lib/src/a.dart']);

      final (code, out, _) = run([
        'missing',
        '--manifest',
        scope,
        '--ledger',
        record,
      ]);

      expect(code, 0);
      expect(out.trim().split('\n'), ['zorphy/lib/src/b.dart']);
    });

    test('a manifest that does not exist is a configuration error', () {
      // Reading it as an empty manifest would silently report no unswept work
      // and send the ratchet back to backlog promotion.
      final (code, _, err) = run([
        'missing',
        '--manifest',
        '${work.path}/zorphy/mutation-scope.xml',
        '--ledger',
        ledger(const []),
      ]);

      expect(code, 2);
      expect(err, contains('no manifest'));
    });

    test('resolves a sibling package reached with a ../ entry', () {
      // The `zorphy` manifest owns the annotation tree through `../` entries,
      // and the ledger spells every row repository-relative. A row written as
      // `../zorphy_annotation/lib/x.dart` would be a ledger the manifest can
      // never match, so `missing` would re-sweep that file on every pass.
      final scope = manifest('zorphy', ['../zorphy_annotation/lib/src/x.dart']);
      final record = ledger(['zorphy_annotation/lib/src/x.dart']);

      final (code, out, _) = run([
        'missing',
        '--manifest',
        scope,
        '--ledger',
        record,
      ]);

      expect(code, 0);
      expect(out.trim(), isEmpty);
    });
  });

  group('batch', () {
    test('takes the cheapest, and an unmeasured file reads as zero', () {
      // An unmeasured file is NOT skipped here, unlike the backlog selection: a
      // scoped file nobody has counted is still a scoped file nobody has graded,
      // and dropping it for want of a number leaves the hole open.
      final scope = manifest('zorphy', [
        'lib/src/heavy.dart',
        'lib/src/unmeasured.dart',
      ]);
      // A weights table lives beside its package, which is how the tool learns
      // the prefix its rows are relative to.
      final table = File('${work.path}/zorphy/mutation-weights.txt')
        ..writeAsStringSync('lib/src/heavy.dart 40\n');

      final (code, out, _) = run([
        'batch',
        '--manifest',
        scope,
        '--ledger',
        ledger(const []),
        '--weights',
        table.path,
        '--budget',
        '60',
        '--max-files',
        '3',
      ]);

      expect(code, 0);
      expect(out.trim().split('\n'), [
        '0\tzorphy/lib/src/unmeasured.dart',
        '40\tzorphy/lib/src/heavy.dart',
      ]);
    });

    test('takes the first file even when it alone exceeds the budget', () {
      // An empty batch is not a smaller batch, it is the hole left standing.
      final scope = manifest('zorphy', ['lib/src/heavy.dart']);
      final table = File('${work.path}/zorphy/mutation-weights.txt')
        ..writeAsStringSync('lib/src/heavy.dart 400\n');

      final (_, out, _) = run([
        'batch',
        '--manifest',
        scope,
        '--ledger',
        ledger(const []),
        '--weights',
        table.path,
        '--budget',
        '60',
        '--max-files',
        '3',
      ]);

      expect(out.trim(), '400\tzorphy/lib/src/heavy.dart');
    });

    test('honours --max-files', () {
      final scope = manifest('zorphy', [
        'lib/src/a.dart',
        'lib/src/b.dart',
        'lib/src/c.dart',
      ]);

      final (_, out, _) = run([
        'batch',
        '--manifest',
        scope,
        '--ledger',
        ledger(const []),
        '--budget',
        '60',
        '--max-files',
        '2',
      ]);

      expect(out.trim().split('\n'), hasLength(2));
    });

    test('a manifest that does not exist is a configuration error', () {
      final (code, _, err) = run([
        'batch',
        '--manifest',
        '${work.path}/zorphy/mutation-scope.xml',
        '--ledger',
        ledger(const []),
        '--budget',
        '60',
        '--max-files',
        '3',
      ]);

      expect(code, 2);
      expect(err, contains('no manifest'));
    });
  });

  group('record', () {
    test('appends sorted, deduplicated, under the header', () {
      final record = ledger(['zorphy/lib/src/a.dart']);

      final (code, _, _) = run([
        'record',
        '--ledger',
        record,
        '--row',
        'zorphy/lib/src/c.dart',
        '--row',
        'zorphy/lib/src/a.dart',
      ]);

      expect(code, 0);
      final written = File(record).readAsLinesSync();
      expect(written.first, startsWith('#'));
      expect(written.where((line) => !line.startsWith('#')).toList(), [
        'zorphy/lib/src/a.dart',
        'zorphy/lib/src/c.dart',
      ]);
    });

    test('keeps a comment a human added to the ledger', () {
      // A rewrite from the constant header would silently drop it.
      final record = ledger(['zorphy/lib/src/a.dart']);
      File(record).writeAsStringSync(
        '# a comment\n# a human note\nzorphy/lib/src/a.dart\n',
      );

      final (code, _, _) = run([
        'record',
        '--ledger',
        record,
        '--row',
        'zorphy/lib/src/b.dart',
      ]);

      expect(code, 0);
      final written = File(record).readAsLinesSync();
      expect(written, contains('# a human note'));
      expect(written.where((line) => !line.startsWith('#')).toList(), [
        'zorphy/lib/src/a.dart',
        'zorphy/lib/src/b.dart',
      ]);
    });
  });

  group('check', () {
    test('a scoped file missing from the ledger is NOT a failure', () {
      // That case is the ratchet's work. Making it a red gate would turn one
      // merge into a repository that cannot go green until a scheduled pass
      // runs, which is how a gate stops being read.
      final scope = manifest('zorphy', ['lib/src/a.dart', 'lib/src/b.dart']);
      final (code, _, _) = run([
        'check',
        '--manifest',
        scope,
        '--ledger',
        ledger(['zorphy/lib/src/a.dart']),
      ]);

      expect(code, 0);
    });

    test(
      'a row that names no scoped file fails, because it is a stale claim',
      () {
        final scope = manifest('zorphy', ['lib/src/a.dart']);
        final (code, _, err) = run([
          'check',
          '--manifest',
          scope,
          '--ledger',
          ledger(['zorphy/lib/src/a.dart', 'zorphy/lib/src/gone.dart']),
        ]);

        expect(code, 1);
        expect(err, contains('zorphy/lib/src/gone.dart'));
      },
    );

    test('a duplicate row fails', () {
      final scope = manifest('zorphy', ['lib/src/a.dart']);
      final (code, _, err) = run([
        'check',
        '--manifest',
        scope,
        '--ledger',
        ledger(['zorphy/lib/src/a.dart', 'zorphy/lib/src/a.dart']),
      ]);

      expect(code, 1);
      expect(err, contains('duplicate'));
    });

    test('the committed ledger names only scoped files', () {
      // The real invariant on the real tree: a row that outlives its manifest
      // entry is a claim about a file this repository no longer grades.
      final root = Directory.current.parent.path;
      final (code, _, err) = run([
        'check',
        '--manifest',
        '$root/zorphy/mutation-scope.xml',
        '--manifest',
        '$root/zorphy_migrator/mutation-scope.xml',
        '--ledger',
        '$root/zorphy/mutation-swept.txt',
      ]);

      expect(code, 0, reason: err);
    });
  });
}
