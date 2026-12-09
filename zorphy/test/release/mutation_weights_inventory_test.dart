import 'dart:io';

import 'package:test/test.dart';
import 'package:zuraffa_mutation_gate/zuraffa_mutation_gate.dart'
    show MutationScope, MutationWeights;

/// The committed partition table must describe the committed scope.
///
/// `mutation-weights.txt` is the mutant mass each scoped file contributes, and
/// `--emit-shard-config` fills slices from it. Nothing about that is self-
/// correcting in a way a human would notice: a file added to `mutation-scope.xml`
/// without a row here sweeps with mass **0**, so it lands in whichever slice has
/// room — usually the last — and the shard that owns it is the one that finishes
/// last. A table row for a file no longer in the scope is dead weight that makes
/// the partition look balanced while it is not.
///
/// This is the census check, cheap: it reads two text files. Re-measure with
/// `bash scripts/mutation_gate.sh --measure-weights mutation-weights.txt`.
void main() {
  // This package owns `mutation-scope.xml`; the migrator's scope is tiny (three
  // files) and is not sharded, so it carries no table.
  group('mutation-weights.txt describes exactly the scope', () {
    test('every scoped file has a measured mass, and every row names a scoped file', () {
      final scope = File('mutation-scope.xml');
      final weights = File('mutation-weights.txt');
      expect(
        scope.existsSync(),
        isTrue,
        reason: 'mutation-scope.xml is missing',
      );
      expect(
        weights.existsSync(),
        isTrue,
        reason:
            'mutation-weights.txt is missing — the shards partition by it, and '
            'without it they fall back to file counts',
      );

      final scoped = _entries(
        scope.readAsStringSync(),
        'file',
      ).map(MutationScope.normalizePath);
      expect(scoped, isNotEmpty, reason: 'the scope lists no files');

      // The census reads the parser the shards read, not a copy of it: a local
      // re-implementation is free to drift from the producer — last-wins
      // duplicates, no `normalizePath`, a `\s+` split where the producer splits
      // on the last space — and the drift makes the census validate a partition
      // the shards do not use (issue #856).
      final table = MutationWeights.parse(weights.readAsStringSync()).byPath;
      expect(table, isNotEmpty, reason: 'the weights table lists no rows');

      final unmeasured = scoped.where(
        (String path) => !table.containsKey(path),
      );
      expect(
        unmeasured,
        isEmpty,
        reason:
            'these scoped files sweep with mass 0 (re-measure the table):\n'
            '${unmeasured.join('\n')}',
      );

      final scopedSet = scoped.toSet();
      final stale = table.keys.where(
        (String path) => !scopedSet.contains(path),
      );
      expect(
        stale,
        isEmpty,
        reason:
            'these table rows name files the scope no longer judges (re-measure '
            'the table):\n${stale.join('\n')}',
      );
    });
  });

  // The census above calls the producer's parser, so the guards that make a bad
  // row fail closed live in `zuraffa_mutation_gate` — and the census is only as
  // safe as they are. These pin the contract it depends on from here: a row that
  // cannot be read as a mass throws, it never reads as 0 (issue #856). A silent 0
  // puts that file in whichever slice has room, the imbalance this table exists to
  // prevent, and it fails the gate nowhere.
  group('the parser the census reads fails closed', () {
    test('a non-numeric mass throws instead of reading as 0', () {
      expect(
        () => MutationWeights.parse('lib/src/a.dart n/a\n'),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            contains('non-numeric mass'),
          ),
        ),
      );
    });

    test('a negative mass throws instead of shrinking the partition', () {
      // `int.tryParse('-3')` is -3, not null, so the non-numeric guard above does
      // not catch this: without the sign check the row lands as negative mass and
      // the slice it names is planned as *lighter* than it is.
      expect(
        () => MutationWeights.parse('lib/src/a.dart -3\n'),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            contains('non-numeric mass'),
          ),
        ),
      );
    });

    test('a row with no mass at all throws', () {
      expect(
        () => MutationWeights.parse('lib/src/a.dart\n'),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            contains('is not "<path> <count>"'),
          ),
        ),
      );
    });

    test('the error names the offending line', () {
      // The one moment a human reads this message, it has to point at the row
      // they have to fix.
      expect(
        () => MutationWeights.parse('lib/src/a.dart 1\nlib/src/b.dart n/a\n'),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            contains('line 2'),
          ),
        ),
      );
    });
  });

  group('the parser reads the producer, not a format of our own', () {
    /// The exact text `zuraffa_mutation_gate`'s `MutationWeights.encode` writes:
    /// two comment lines, then one `<path> <count>` row per scoped file. The
    /// fixture below is that shape rather than bare rows, because a parser that
    /// only ever sees bare rows is untested against what the producer emits —
    /// the two `#` lines would be scheduled as phantom mass-0 files (issue #856).
    const producer =
        '# Mutant-mass weights for zmutation_gate\n'
        '# <repo-relative path> <mutant count>\n'
        'lib/src/a.dart 27\n'
        'lib/src/b.dart 0\n';

    test("the producer's header lines are comments, never rows", () {
      expect(MutationWeights.parse(producer).byPath, {
        'lib/src/a.dart': 27,
        'lib/src/b.dart': 0,
      });
    });

    test('the committed table parses as the producer writes it', () {
      final committed = File('mutation-weights.txt').readAsStringSync();
      expect(
        committed.split('\n').take(2),
        [
          '# Mutant-mass weights for zmutation_gate',
          '# <repo-relative path> <mutant count>',
        ],
        reason: 'the header moved; the parser below is pinned to the producer',
      );
      expect(MutationWeights.parse(committed).byPath, isNotEmpty);
    });

    test('a repeated path accumulates, it does not overwrite', () {
      // "The file is line oriented so a CI step can append to it without a
      // parser" — so an appended or merge-unioned table is legal, and a last-wins
      // read computes a mass smaller than the one the gate partitions by. That is
      // the silent under-count this census exists to catch, one layer up.
      expect(
        MutationWeights.parse('lib/src/a.dart 27\nlib/src/a.dart 3\n').byPath,
        {'lib/src/a.dart': 30},
      );
    });

    test('a path holding a space is one row, not a malformed one', () {
      // The producer splits on the LAST space; a `\s+` split would reject this
      // row and blame the table for a legal path.
      expect(MutationWeights.parse('lib/src/a b.dart 5\n').byPath, {
        'lib/src/a b.dart': 5,
      });
    });

    test('a path is normalized, so `./` and `\` name the same file', () {
      // `MutationScope.normalizePath` is what the producer applies and what the
      // census applies to the scope, so a legal `./lib/src/a.dart` row names the
      // file the manifest names rather than a second, unmeasured key.
      expect(MutationWeights.parse('./lib/src/a.dart 7\n').byPath, {
        'lib/src/a.dart': 7,
      });
      expect(MutationWeights.parse('lib\\src\\a.dart 7\n').byPath, {
        'lib/src/a.dart': 7,
      });
    });
  });
}

/// The text of every `<tag>…</tag>` in [xml], trimmed.
List<String> _entries(String xml, String tag) {
  final matches = RegExp('<$tag>([^<]*)</$tag>').allMatches(xml);
  return matches.map((RegExpMatch m) => m.group(1)!.trim()).toList()..sort();
}
