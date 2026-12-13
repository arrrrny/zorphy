import 'package:test/test.dart';
import 'package:zorphy/src/emission/wire_kind.dart';

void main() {
  test('every wire kind has the exact unique matrix key', () {
    const expected = {
      WireKind.string: 'String',
      WireKind.integer: 'int',
      WireKind.boolean: 'bool',
      WireKind.doubleKind: 'double',
      WireKind.numKind: 'num',
      WireKind.dateTime: 'DateTime',
      WireKind.duration: 'Duration',
      WireKind.enumeration: 'enum',
      WireKind.uint8List: 'Uint8List',
      WireKind.uri: 'Uri',
      WireKind.nestedEntity: 'nested entity',
      WireKind.patch: 'ZorphyPatch<T>',
      WireKind.typeParam: 'generic type param (T)',
      WireKind.list: 'List<T>',
      WireKind.stringKeyMap: 'Map<String, V>',
      WireKind.set: 'Set<T>',
      WireKind.nonStringKeyMap: 'Map<K, V> (non-String key)',
      WireKind.scalarCatchAll: 'scalar catch-all',
      WireKind.listEnum: 'List<enum>',
      WireKind.stringKeyEnumMap: 'Map<String, enum>',
    };

    expect(WireKind.values, expected.keys.toList());
    for (final entry in expected.entries) {
      expect(entry.key.matrixKey, entry.value);
    }
    expect(allWireKindKeys, expected.values.toSet());
    expect(allWireKindKeys.length, WireKind.values.length);
  });

  test('boundary and patch classifier sets preserve their exact members', () {
    const common = {
      WireKind.string,
      WireKind.integer,
      WireKind.boolean,
      WireKind.doubleKind,
      WireKind.numKind,
      WireKind.dateTime,
      WireKind.duration,
      WireKind.enumeration,
      WireKind.uint8List,
      WireKind.uri,
      WireKind.nestedEntity,
      WireKind.list,
      WireKind.stringKeyMap,
      WireKind.nonStringKeyMap,
      WireKind.scalarCatchAll,
      WireKind.listEnum,
      WireKind.stringKeyEnumMap,
    };

    // `Set<T>` crossed the boundary in #1024: both classifiers carry the set
    // bucket now, the boundary one element-wise and the patch one as well.
    expect(boundaryClassifiedKinds, {
      ...common,
      WireKind.typeParam,
      WireKind.patch,
      WireKind.set,
    });
    expect(patchClassifiedKinds, {...common, WireKind.set});
  });

  test('seed classifier set preserves its exact members', () {
    expect(seedClassifiedKinds, {
      WireKind.string,
      WireKind.integer,
      WireKind.boolean,
      WireKind.doubleKind,
      WireKind.numKind,
      WireKind.dateTime,
      WireKind.duration,
      WireKind.enumeration,
      WireKind.uint8List,
      WireKind.uri,
      // A nested `$`-declared contract seeds by recursion into its own
      // `<Clean>MockData.single(seed:)` (#821).
      WireKind.nestedEntity,
      WireKind.list,
      WireKind.set,
      WireKind.stringKeyMap,
      WireKind.nonStringKeyMap,
      WireKind.scalarCatchAll,
      // Enum collections seed by index through the element type's `values`
      // (#1025), so the seeder now classifies both collection kinds.
      WireKind.listEnum,
      WireKind.stringKeyEnumMap,
    });
  });

  test('recognized keys are the union of all classifier sets', () {
    expect(
      recognizedWireKindKeys,
      {
        ...boundaryClassifiedKinds,
        ...patchClassifiedKinds,
        ...seedClassifiedKinds,
      }.map((kind) => kind.matrixKey).toSet(),
    );
    expect(recognizedWireKindKeys, allWireKindKeys);
  });
}
