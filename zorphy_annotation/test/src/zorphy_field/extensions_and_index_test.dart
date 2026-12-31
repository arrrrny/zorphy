import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// TDD5 (issue #1600) — direct mirrored unit tests for the unmirrored
// `zorphy_annotation` runtime primitives in
// `lib/src/zorphy_field/extensions_and_index.dart`: the `ZorphyFieldListX`
// index lookup (`byPointer`) over a field registry and the fail-closed
// `StateError` on an accessor-less (annotation-form) descriptor. The primitives
// were only exercised indirectly through codegen tests; these pin the edge
// contracts directly.

final class Prod {
  final String id;
  final String sku;
  final double price;

  const Prod(this.id, this.sku, this.price);
}

// Runtime descriptors (the shape the generator emits), including one whose WIRE
// name differs from its Dart name (`sku` / `sku_code`) so the lookup can be
// checked to resolve by wire name and report the Dart name.
final ZorphyField<Prod, String> idField = ZorphyField<Prod, String>(
  name: 'id',
  jsonKey: 'id',
  pointer: '/id',
  get: (p) => p.id,
  set: (p, v) => Prod(v, p.sku, p.price),
);
final ZorphyField<Prod, String> skuField = ZorphyField<Prod, String>(
  name: 'sku',
  jsonKey: 'sku_code',
  pointer: '/sku_code',
  get: (p) => p.sku,
  set: (p, v) => Prod(p.id, v, p.price),
);
final ZorphyField<Prod, double> priceField = ZorphyField<Prod, double>(
  name: 'price',
  jsonKey: 'price',
  pointer: '/price',
  get: (p) => p.price,
  set: (p, v) => Prod(p.id, p.sku, v),
);

// The erased registry (`<Entity>Fields.all` shape): `List<ZorphyField<Prod,
// Object?>>`, which is what `ZorphyFieldListX.byPointer` is defined on.
final List<ZorphyField<Prod, Object?>> registry = [
  idField.asObject,
  skuField.asObject,
  priceField.asObject,
];

void main() {
  group('field registry index lookup', () {
    // The index resolves a descriptor by its wire pointer and reports both the
    // Dart name and the wire name; an unknown key does not resolve to a wrong
    // field, and an accessor-less (annotation-form) descriptor fails closed
    // with a StateError instead of a raw TypeError.
    test('index lookup resolves field descriptor by wire name and Dart name; throws StateError on unknown key', () {
      // resolve by the WIRE pointer (wire name `sku_code`) -> descriptor whose
      // Dart name is `sku` and wire name is `sku_code`
      final byWire = registry.byPointer('/sku_code');
      expect(byWire, isNotNull);
      if (byWire == null) {
        fail('byPointer missed /sku_code'); // promotes non-null
      }
      expect(byWire.name, 'sku'); // Dart name
      expect(byWire.jsonKey, 'sku_code'); // wire name
      expect(byWire.pointer, '/sku_code');

      // resolve by a pointer whose wire name equals the Dart name
      expect(registry.byPointer('/price')!.name, 'price');
      expect(registry.byPointer('/price')!.jsonKey, 'price');
      expect(registry.byPointer('/id')!.name, 'id');

      // the resolved descriptor reads/writes through its accessors
      final prod = const Prod('p1', 'S-1', 9.5);
      expect(byWire.get(prod), 'S-1');
      expect(byWire.set(prod, 'S-2').sku, 'S-2');

      // an unknown key: the lookup returns null, never a wrong field
      expect(registry.byPointer('/nope'), isNull);
      expect(
        registry.byPointer('/sku'),
        isNull,
      ); // the Dart name is not the wire key

      // an accessor-less (annotation-form) descriptor is a fail-closed
      // StateError on read/write — an unknown/unbacked key, not a silent default
      const annotationForm = ZorphyField<Prod, String>(
        name: 'ghost',
        jsonKey: 'ghost',
        pointer: '/ghost',
      );
      expect(() => annotationForm.get(prod), throwsStateError);
      expect(() => annotationForm.set(prod, 'x'), throwsStateError);
      // and the registry still resolves the real fields after that
      expect(registry.byPointer('/price')!.get(prod), 9.5);
    });
  });
}
