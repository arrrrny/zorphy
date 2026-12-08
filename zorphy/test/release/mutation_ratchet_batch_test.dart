import 'dart:io';

import 'package:test/test.dart';

/// `scripts/mutation_ratchet_batch.py` — the ratchet's batch decision.
///
/// `scripts/mutation_ratchet.sh` censuses each package's backlog files from
/// `zorphy`, so a sibling package's files come back as `../<pkg>/lib/…` while
/// this package's come back as `lib/…`. The registry spells both as `<pkg>/…`,
/// and the batch is chosen by MASS: the cheapest files that fit the mutant
/// budget. When the two spellings disagreed, every sibling package's row
/// measured as mass 0, sorted first, and the ratchet promoted a "0-mutant"
/// batch that was really 250 mutants — a sweep that outlived the job's
/// 90-minute timeout on every single run (zorphy#836). The keying and the
/// selection are one testable script so this cannot happen silently again.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/mutation_ratchet_batch.py',
  );

  late Directory work;

  setUp(() {
    work = Directory.systemTemp.createTempSync('mutation-ratchet-batch-');
  });

  tearDown(() {
    if (work.existsSync()) work.deleteSync(recursive: true);
  });

  /// Writes a registry and each package's census file, then runs the selection.
  List<String> select({
    required String registry,
    required Map<String, String> census,
    int budget = 60,
    int maxFiles = 3,
  }) {
    final registryFile = File('${work.path}/backlog.txt')
      ..writeAsStringSync(registry);
    final args = <String>[
      script.path,
      '--registry',
      registryFile.path,
      '--budget',
      '$budget',
      '--max-files',
      '$maxFiles',
    ];
    census.forEach((pkg, rows) {
      final weights = File('${work.path}/$pkg-weights.txt')
        ..writeAsStringSync(rows);
      args.addAll(['--weights', '$pkg=${weights.path}']);
    });
    final result = Process.runSync('python3', args);
    expect(result.exitCode, 0, reason: 'selection failed: ${result.stderr}');
    return (result.stdout as String)
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .toList();
  }

  test('the script exists', () {
    expect(script.existsSync(), isTrue);
  });

  /// Runs the script with [args] and returns the raw result.
  ProcessResult run(List<String> args) =>
      Process.runSync('python3', [script.path, ...args]);

  group('the error contract', () {
    test('a --weights spec without = is a usage error', () {
      final registryFile = File('${work.path}/backlog.txt')
        ..writeAsStringSync('zorphy/lib/src/a.dart\tin flight\n');

      final result = run([
        '--registry',
        registryFile.path,
        '--budget',
        '60',
        '--max-files',
        '3',
        '--weights',
        'zorphy',
      ]);

      expect(result.exitCode, 2);
      expect(result.stderr, contains('--weights wants <pkg>=<file>'));
    });

    test('a census file that cannot be read is a configuration error', () {
      // `mutation_ratchet.sh` reads exit 1 as "survivors reported" and exit 2
      // as a configuration error; a vanished census is the latter, never the
      // former (zorphy#836 was five runs misdiagnosed as weak tests).
      final registryFile = File('${work.path}/backlog.txt')
        ..writeAsStringSync('zorphy/lib/src/a.dart\tin flight\n');

      final result = run([
        '--registry',
        registryFile.path,
        '--budget',
        '60',
        '--max-files',
        '3',
        '--weights',
        'zorphy=${work.path}/missing-weights.txt',
      ]);

      expect(result.exitCode, 2);
      expect(result.stderr, contains('missing-weights.txt'));
    });

    test('a non-numeric mutant count is a configuration error', () {
      final registryFile = File('${work.path}/backlog.txt')
        ..writeAsStringSync('zorphy/lib/src/a.dart\tin flight\n');
      final weights = File('${work.path}/zorphy-weights.txt')
        ..writeAsStringSync('lib/src/a.dart 2x\n');

      final result = run([
        '--registry',
        registryFile.path,
        '--budget',
        '60',
        '--max-files',
        '3',
        '--weights',
        'zorphy=${weights.path}',
      ]);

      expect(result.exitCode, 2);
      expect(result.stderr, contains('not a mutant count'));
    });
  });

  group('keying a census row', () {
    test("a sibling package's row is keyed the way the registry spells it", () {
      // The census measures `../zorphy_migrator/lib/src/cli.dart` at 90
      // mutants; the registry names the same file `zorphy_migrator/lib/src/…`.
      // Prefixing the package name unconditionally produced
      // `zorphy_migrator/zorphy_migrator/lib/src/…`, which matched nothing, so
      // the 90 measured mutants were read as 0 and this file led the batch.
      final batch = select(
        registry:
            'zorphy_migrator/lib/src/cli.dart\tunearned promotion (#840)\n',
        census: {'zorphy_migrator': '../zorphy_migrator/lib/src/cli.dart 90\n'},
      );

      expect(batch, ['90\tzorphy_migrator/lib/src/cli.dart']);
    });

    test("this package's own row gains the package prefix exactly once", () {
      final batch = select(
        registry: 'zorphy/lib/src/canonical_json.dart\tmeasured 2 mutants\n',
        census: {'zorphy': 'lib/src/canonical_json.dart 2\n'},
      );

      expect(batch, ['2\tzorphy/lib/src/canonical_json.dart']);
    });

    test('a row already carrying its package name is not prefixed twice', () {
      final batch = select(
        registry: 'zorphy_annotation/lib/src/patch_wire.dart\tin flight\n',
        census: {
          'zorphy_annotation':
              '../zorphy_annotation/lib/src/patch_wire.dart 260\n',
        },
      );

      expect(batch, ['260\tzorphy_annotation/lib/src/patch_wire.dart']);
    });

    test('a leading ./ is normalized like a leading ../', () {
      final batch = select(
        registry: 'zorphy/lib/src/canonical_json.dart\tmeasured 2 mutants\n',
        census: {'zorphy': './lib/src/canonical_json.dart 2\n'},
      );

      expect(batch, ['2\tzorphy/lib/src/canonical_json.dart']);
    });

    test('every emitted path is a registry path, never a doubled one', () {
      const registry =
          'zorphy_migrator/lib/src/mapping.dart\tin flight\n'
          'zorphy_annotation/lib/src/lens.dart\tin flight\n'
          'zorphy/lib/src/merge/merge_types.dart\tin flight\n';
      final batch = select(
        registry: registry,
        census: {
          'zorphy_migrator': '../zorphy_migrator/lib/src/mapping.dart 52\n',
          'zorphy_annotation': '../zorphy_annotation/lib/src/lens.dart 0\n',
          'zorphy': 'lib/src/merge/merge_types.dart 1\n',
        },
        maxFiles: 5,
      );

      final registryPaths = registry
          .split('\n')
          .where((line) => line.trim().isNotEmpty)
          .map((line) => line.split('\t').first)
          .toSet();
      for (final line in batch) {
        expect(
          registryPaths,
          contains(line.split('\t').last),
          reason: 'the batch named a path the registry cannot strip: $line',
        );
      }
    });
  });

  group('choosing the cheapest files that fit', () {
    test('an unmeasured file is skipped, never guessed at zero', () {
      // `mass.get(path, 0)` made a file the census never reported sort FIRST,
      // which is how a promotion gets picked blind.
      final batch = select(
        registry:
            'zorphy_migrator/lib/src/rewriter.dart\tin flight\n'
            'zorphy/lib/src/merge/merge_types.dart\tin flight\n',
        census: {'zorphy': 'lib/src/merge/merge_types.dart 1\n'},
      );

      expect(batch, ['1\tzorphy/lib/src/merge/merge_types.dart']);
    });

    test('a registry entry the census never measured is named on stderr', () {
      // The skip is right, but it must not be silent: a reintroduced spelling
      // mismatch would otherwise stop the backlog from shrinking with no
      // diagnostic at all.
      final registryFile = File('${work.path}/backlog.txt')
        ..writeAsStringSync(
          'zorphy_migrator/lib/src/rewriter.dart\tin flight\n'
          'zorphy/lib/src/merge/merge_types.dart\tin flight\n',
        );
      final weights = File('${work.path}/zorphy-weights.txt')
        ..writeAsStringSync('lib/src/merge/merge_types.dart 1\n');

      final result = run([
        '--registry',
        registryFile.path,
        '--budget',
        '60',
        '--max-files',
        '3',
        '--weights',
        'zorphy=${weights.path}',
      ]);

      expect(result.exitCode, 0);
      expect(
        result.stderr,
        contains(
          '1 registry entry unmeasured, skipped: '
          'zorphy_migrator/lib/src/rewriter.dart',
        ),
      );
      expect(result.stdout, '1\tzorphy/lib/src/merge/merge_types.dart\n');
    });

    test('a measured zero is a real mass and sorts first', () {
      final batch = select(
        registry:
            'zorphy/lib/src/canonical_json.dart\tmeasured 2 mutants\n'
            'zorphy_annotation/lib/src/lens.dart\tmeasured 0 mutants\n',
        census: {
          'zorphy': 'lib/src/canonical_json.dart 2\n',
          'zorphy_annotation': '../zorphy_annotation/lib/src/lens.dart 0\n',
        },
      );

      expect(batch, [
        '0\tzorphy_annotation/lib/src/lens.dart',
        '2\tzorphy/lib/src/canonical_json.dart',
      ]);
    });

    test('the batch respects the mutant budget and the file cap', () {
      // Ascending mass 20, 25, 30, 40 with a budget of 60: 20+25 fits, adding
      // 30 or 40 would not. A measured mass is what keeps the sweep inside the
      // job that runs it.
      final batch = select(
        registry:
            'zorphy_migrator/lib/src/a.dart\tin flight\n'
            'zorphy_migrator/lib/src/b.dart\tin flight\n'
            'zorphy_migrator/lib/src/c.dart\tin flight\n'
            'zorphy_migrator/lib/src/d.dart\tin flight\n',
        census: {
          'zorphy_migrator':
              '../zorphy_migrator/lib/src/a.dart 20\n'
              '../zorphy_migrator/lib/src/b.dart 25\n'
              '../zorphy_migrator/lib/src/c.dart 30\n'
              '../zorphy_migrator/lib/src/d.dart 40\n',
        },
        maxFiles: 4,
      );

      expect(batch, [
        '20\tzorphy_migrator/lib/src/a.dart',
        '25\tzorphy_migrator/lib/src/b.dart',
      ]);
    });

    test('max-files caps the batch even when the budget would allow more', () {
      final batch = select(
        registry:
            'zorphy/lib/src/a.dart\tin flight\n'
            'zorphy/lib/src/b.dart\tin flight\n'
            'zorphy/lib/src/c.dart\tin flight\n',
        census: {
          'zorphy': 'lib/src/a.dart 1\nlib/src/b.dart 1\nlib/src/c.dart 1\n',
        },
        maxFiles: 2,
      );

      expect(batch, ['1\tzorphy/lib/src/a.dart', '1\tzorphy/lib/src/b.dart']);
    });

    test('a backlog with nothing measured yields an empty batch', () {
      final batch = select(
        registry: 'zorphy_migrator/lib/src/rewriter.dart\tin flight\n',
        census: {'zorphy_migrator': '# nothing measured\n'},
      );

      expect(batch, isEmpty);
    });
  });
}
