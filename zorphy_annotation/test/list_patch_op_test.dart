import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

/// Regression tests for issue #1443: `ListReplaceAll.==` is deep while its
/// `hashCode` was shallow, and the patch deltas inherit that inconsistency
/// through their ops.
void main() {
  group('ListReplaceAll hash/equals consistency', () {
    test('equal nested lists with distinct instances hash equally', () {
      final a = ListReplaceAll<List<int>>(<List<int>>[
        <int>[1],
      ]);
      final b = ListReplaceAll<List<int>>(<List<int>>[
        <int>[1],
      ]);
      expect(a, equals(b)); // the deep equality already holds
      expect(a.hashCode, b.hashCode); // was: shallow Object.hashAll(items)
    });

    test(
      'nested list/map parity across ListPatchOp, MapPatchOp and the deltas',
      () {
        final listOpA = ListReplaceAll<Object?>(<Object?>[
          <int>[1],
          <String, Object?>{'k': 1},
        ]);
        final listOpB = ListReplaceAll<Object?>(<Object?>[
          <int>[1],
          <String, Object?>{'k': 1},
        ]);
        expect(listOpA, equals(listOpB));
        expect(listOpA.hashCode, listOpB.hashCode);

        final mapOpA = MapReplaceAll<String, Object?>(<String, Object?>{
          'x': <int>[1],
        });
        final mapOpB = MapReplaceAll<String, Object?>(<String, Object?>{
          'x': <int>[1],
        });
        expect(mapOpA, equals(mapOpB));
        expect(mapOpA.hashCode, mapOpB.hashCode);

        final listDeltaA = ListPatchDelta<Object?>([listOpA]);
        final listDeltaB = ListPatchDelta<Object?>([listOpB]);
        expect(listDeltaA, equals(listDeltaB));
        expect(listDeltaA.hashCode, listDeltaB.hashCode);

        final mapDeltaA = MapPatchDelta<String, Object?>([mapOpA]);
        final mapDeltaB = MapPatchDelta<String, Object?>([mapOpB]);
        expect(mapDeltaA, equals(mapDeltaB));
        expect(mapDeltaA.hashCode, mapDeltaB.hashCode);
      },
    );
  });
}
