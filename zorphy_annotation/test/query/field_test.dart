// Paired test for `zorphy_annotation/lib/src/query/field.dart` `Field`
// (zorphy#1585, CQ09). The descriptor stores its name and the optional
// read/write bridges; a getter-less field is descriptive; and the write bridge
// receives the raw value so the generated `Object?`-widened cast contract
// (zorphy#301) applies: a correctly typed value writes through, a mistyped one
// fails as a TypeError.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Item {
  final String name;
  final int qty;
  final String? note;

  const Item(this.name, this.qty, [this.note]);
}

/// The bridge a generated descriptor installs: the field is widened to
/// `Object?` on the way in and cast to the real type on the way out.
Item setQty(Item entity, Object? value) =>
    Item(entity.name, value as int, entity.note);

void main() {
  group('Field stores its name and the optional bridges', () {
    test('name, getter and setter are all reachable', () {
      final name = Field<Item, String>(
        'name',
        (e) => e.name,
        (e, v) => Item(v as String, e.qty, e.note),
      );
      expect(name.name, 'name');
      expect(name.getValue!(const Item('alpha', 1)), 'alpha');
      expect(
        name.setValue!(const Item('alpha', 1), 'beta'),
        isA<Item>().having((i) => i.name, 'name', 'beta'),
      );
    });

    test('a descriptor-only field has null accessors', () {
      final missing = Field<Item, String>('missing');
      expect(missing.name, 'missing');
      expect(missing.getValue, isNull);
      expect(missing.setValue, isNull);
    });

    test('a getter-only field leaves setValue null', () {
      final getterOnly = Field<Item, int>('qty', (e) => e.qty);
      expect(getterOnly.getValue, isNotNull);
      expect(getterOnly.setValue, isNull);
    });

    test('a setter-only field leaves getValue null', () {
      final setterOnly = Field<Item, int>(
        'qty',
        null,
        (e, v) => Item(e.name, v as int, e.note),
      );
      expect(setterOnly.getValue, isNull);
      expect(setterOnly.setValue, isNotNull);
    });
  });

  group('the write bridge writes through and validates by cast', () {
    test('a correctly typed value writes through', () {
      final qty = Field<Item, int>('qty', (e) => e.qty, setQty);
      final rebuilt = qty.setValue!(const Item('alpha', 1), 99);
      expect(rebuilt.name, 'alpha');
      expect(rebuilt.qty, 99);
      expect(rebuilt.note, isNull);
    });

    test('a mistyped value fails as TypeError through the widened bridge', () {
      final qty = Field<Item, int>('qty', (e) => e.qty, setQty);
      expect(
        () => qty.setValue!(const Item('alpha', 1), 'not-an-int'),
        throwsA(isA<TypeError>()),
      );
    });

    test(
      'null writes through a nullable field but throws on a non-nullable one',
      () {
        final note = Field<Item, String?>(
          'note',
          (e) => e.note,
          (e, v) => Item(e.name, e.qty, v as String?),
        );
        final cleared = note.setValue!(const Item('alpha', 1, 'x'), null);
        expect(cleared.name, 'alpha');
        expect(cleared.qty, 1);
        expect(cleared.note, isNull);

        final qty = Field<Item, int>('qty', (e) => e.qty, setQty);
        expect(
          () => qty.setValue!(const Item('alpha', 1), null),
          throwsA(isA<TypeError>()),
        );
      },
    );
  });
}
