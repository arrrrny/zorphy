import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Item {
  final int value;
  final String? name;

  const Item(this.value, this.name);
}

final Field<Item, int> value = Field<Item, int>('value', (i) => i.value);
final Field<Item, String?> name = Field<Item, String?>('name', (i) => i.name);

/// A descriptor-only field: no getter, so it cannot be evaluated in memory.
final Field<Item, String> noGetter = Field<Item, String>('noGetter');

void main() {
  group('readField (the shared safe field read)', () {
    test('reads the field value through the getter', () {
      expect(readField(value, const Item(7, 'a')), 7);
      expect(readField(name, const Item(1, null)), isNull);
    });

    test('a getter-less field throws a StateError naming the field', () {
      expect(
        () => readField(noGetter, const Item(1, 'x')),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('noGetter'),
          ),
        ),
      );
    });

    test('a present getter returning null is not a missing getter', () {
      final nullable = Field<Item, String?>('nullable', (i) => i.name);
      expect(readField(nullable, const Item(1, null)), isNull);
    });
  });
}
