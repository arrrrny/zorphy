import 'dart:io';

import 'package:test/test.dart';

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
/// This is the census check, cheap: it reads two text files. Re-measure from
/// `zorphy/` on a clean tree:
/// `bash ../scripts/mutation_gate.sh --measure-weights mutation-weights.txt`
/// `--out <dir> --scope mutation-scope.xml`.
///
/// The second group is the **slice-ceiling** check (issue #838). Sharding
/// spreads mutant mass by *file*, so a shard can never finish faster than the
/// heaviest file it owns: `zorphy` runs 16 shards over 2,522 mutants (an ideal
/// slice of ~158), and a single 260-mutant file pinned its shard at 1.6x that
/// ideal however many shards are added. The patch-wire family is partitioned
/// below the floor (`patch_wire.dart` is the facade; its `part` files carry the
/// stages), and this test is what stops the stages being folded back into one
/// file — a re-inline passes every behavior test and quietly restores the tail.
const int idealSliceMutants = 160;

/// The repo-relative stem every patch-wire source shares.
const String patchWireStem = '../zorphy_annotation/lib/src/patch_wire';

/// The facade plus its four stage parts: value coercion, member assembly, the
/// envelope, and the op table.
const int patchWireFamilySize = 5;

/// Whether [path] belongs to the patch-wire partition.
bool inPatchWireFamily(String path) =>
    path == '$patchWireStem.dart' || path.startsWith('$patchWireStem/');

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

      final scoped = _entries(scope.readAsStringSync(), 'file');
      expect(scoped, isNotEmpty, reason: 'the scope lists no files');

      final table = readWeightsTable();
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

      final stale = table.keys.where((String path) => !scoped.contains(path));
      expect(
        stale,
        isEmpty,
        reason:
            'these table rows name files the scope no longer judges (re-measure '
            'the table):\n${stale.join('\n')}',
      );
    });
  });

  // The sharded gate partitions mutant mass by FILE, so one heavy file pins
  // its shard however many shards there are. That is a repo-wide claim now, not
  // a note about a family of exceptions (#1049): every row of the table is
  // under the ideal slice.
  //
  // This guards the table AS COMMITTED, not the live mutant mass. The table is
  // a measurement, and a source that grows after it was taken can pass the
  // slice while its stale row still reads under it; the census above is what
  // answers the current mass, so re-measure and refresh the rows when a source
  // changes shape.
  group('every scoped source stays under the ideal slice', () {
    test('no source carries more than the ideal slice', () {
      final overSlice =
          readWeightsTable().entries
              .where(
                // Exactly the ideal slice pins nothing beyond it; only a file
                // above the slice makes its shard slower than the plan.
                (MapEntry<String, int> entry) =>
                    entry.value > idealSliceMutants,
              )
              .toList(growable: false)
            ..sort((a, b) => a.key.compareTo(b.key));
      expect(
        overSlice,
        isEmpty,
        reason:
            'the shard that owns one of these files cannot finish faster than '
            'its mass, so the whole slice is pinned at that floor (ideal '
            '$idealSliceMutants mutants). Partition the stages into a smaller '
            '`part` instead of inlining them:\n'
            '${overSlice.map((MapEntry<String, int> entry) => '${entry.key} ${entry.value}').join('\n')}',
      );
    });

    test('the patch-wire partition keeps its facade plus four stage parts', () {
      final family =
          readWeightsTable().entries
              .where(
                (MapEntry<String, int> entry) => inPatchWireFamily(entry.key),
              )
              .toList(growable: false)
            ..sort((a, b) => a.key.compareTo(b.key));

      expect(
        family.map((MapEntry<String, int> entry) => entry.key),
        hasLength(patchWireFamilySize),
        reason:
            'the patch-wire partition is $patchWireFamilySize sources: '
            '$patchWireStem.dart as the facade and its four stage parts under '
            '$patchWireStem/. A missing row means a stage file is absent, or '
            'was added to the manifest without re-measuring the table',
      );
    });
  });
}

/// The committed weights table, `path -> mutant count`, comments skipped.
Map<String, int> readWeightsTable() {
  final table = <String, int>{};
  for (final line in File(
    'mutation-weights.txt',
  ).readAsStringSync().split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    table[parts.first] = int.tryParse(parts[1]) ?? 0;
  }
  return table;
}

/// The text of every `<tag>…</tag>` in [xml], trimmed.
List<String> _entries(String xml, String tag) {
  final matches = RegExp('<$tag>([^<]*)</$tag>').allMatches(xml);
  return matches.map((RegExpMatch m) => m.group(1)!.trim()).toList()..sort();
}
