import 'package:test/test.dart';
import 'package:zorphy/src/emission/wire_kind.dart';

/// Pairs with `lib/src/emission/wire_kind.dart` (AGENTS.md §3.9, issue #1118).
///
/// This enum is the single source of truth behind the wire-capability
/// matrix's drift gate, so its invariants are what keep the three emitters
/// from drifting apart.
void main() {
  group('WireKind', () {
    test('every value has a distinct matrix key', () {
      final keys = WireKind.values.map((kind) => kind.matrixKey).toList();
      expect(keys.toSet(), hasLength(keys.length));
    });

    test('the matrix key is the wire-row spelling', () {
      expect(WireKind.string.matrixKey, 'String');
      expect(WireKind.integer.matrixKey, 'int');
      expect(WireKind.nestedEntity.matrixKey, 'nested entity');
      expect(WireKind.typeParam.matrixKey, 'generic type param (T)');
      expect(WireKind.nonStringKeyMap.matrixKey, 'Map<K, V> (non-String key)');
    });

    test('allWireKindKeys is exactly the enum keys', () {
      expect(
        allWireKindKeys,
        WireKind.values.map((kind) => kind.matrixKey).toSet(),
      );
    });
  });

  group('classified kind sets', () {
    for (final entry in <String, Set<WireKind>>{
      'boundary': boundaryClassifiedKinds,
      'patch': patchClassifiedKinds,
      'seed': seedClassifiedKinds,
    }.entries) {
      test('the ${entry.key} set only names real kinds', () {
        expect(entry.value.difference(WireKind.values.toSet()), isEmpty);
      });
    }

    test('recognizedWireKindKeys is the union of the three sets', () {
      final union = <WireKind>{
        ...boundaryClassifiedKinds,
        ...patchClassifiedKinds,
        ...seedClassifiedKinds,
      }.map((kind) => kind.matrixKey).toSet();
      expect(recognizedWireKindKeys, union);
    });
  });
}
