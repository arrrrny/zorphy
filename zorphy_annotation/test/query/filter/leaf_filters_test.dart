import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Item {
  final String name;
  final List<String> tags;
  final List<List<String>> grid;
  final Map<String, int> attrs;

  const Item({
    this.name = 'a',
    this.tags = const [],
    this.grid = const [],
    this.attrs = const {},
  });
}

final ZorphyDescriptorField<Item, String> name =
    ZorphyDescriptorField<Item, String>('name', (i) => i.name);
final ZorphyDescriptorField<Item, List<String>> tags =
    ZorphyDescriptorField<Item, List<String>>('tags', (i) => i.tags);
final ZorphyDescriptorField<Item, List<List<String>>> grid =
    ZorphyDescriptorField<Item, List<List<String>>>('grid', (i) => i.grid);
final ZorphyDescriptorField<Item, Map<String, int>> attrs =
    ZorphyDescriptorField<Item, Map<String, int>>('attrs', (i) => i.attrs);

/// Descriptor-only fields: no getter, so they cannot be evaluated in memory.
final ZorphyDescriptorField<Item, String> noGetter =
    ZorphyDescriptorField<Item, String>('noGetter');
final ZorphyDescriptorField<Item, List<String>> noGetterList =
    ZorphyDescriptorField<Item, List<String>>('noGetterList');

/// Identity field over the value itself, for `Nested`'s inner filter (which
/// matches the focused value, not the entity).
final ZorphyDescriptorField<String, String> identity =
    ZorphyDescriptorField<String, String>('itself', (v) => v);

void main() {
  group('leaf filters (leaf_filters.dart)', () {
    test('Has matches a structurally equal nested collection element', () {
      const item = Item(
        grid: [
          ['x', 'y'],
          ['z'],
        ],
      );
      expect(Has<Item, List<String>>(grid, ['x', 'y']).matches(item), isTrue);
      expect(Has<Item, List<String>>(grid, ['x', 'z']).matches(item), isFalse);
    });

    test('Contains matches a substring and InList matches a contained value deeply', () {
      const item = Item(name: 'alpha', tags: ['x', 'y']);
      expect(Contains<Item, String>(name, 'alp').matches(item), isTrue);
      expect(Contains<Item, String>(name, 'zzz').matches(item), isFalse);
      expect(
        InList<Item, String>(name, ['alpha', 'beta']).matches(item),
        isTrue,
      );
      expect(
        InList<Item, List<String>>(tags, [
          ['x', 'y'],
          ['z'],
        ]).matches(item),
        isTrue,
      );
      expect(
        InList<Item, List<String>>(tags, [
          ['x', 'z'],
        ]).matches(item),
        isFalse,
      );
    });

    test('Nested and the boolean combinators compose', () {
      const item = Item(name: 'alpha', tags: ['x']);
      expect(
        Nested<Item, String>(
          name,
          Eq<String, String>(identity, 'alpha'),
        ).matches(item),
        isTrue,
      );
      expect(
        And<Item>([
          Eq<Item, String>(name, 'alpha'),
          Has<Item, String>(tags, 'x'),
        ]).matches(item),
        isTrue,
      );
      expect(
        Or<Item>([
          Neq<Item, String>(name, 'alpha'),
          Has<Item, String>(tags, 'x'),
        ]).matches(item),
        isTrue,
      );
      expect(Not<Item>(Eq<Item, String>(name, 'beta')).matches(item), isTrue);
    });

    test('a getter-less leaf filter names the field', () {
      expect(
        () => Contains<Item, String>(noGetter, 'x').matches(const Item()),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('noGetter'),
          ),
        ),
      );
      expect(
        () => Has<Item, String>(noGetterList, 'x').matches(const Item()),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('noGetterList'),
          ),
        ),
      );
    });
  });
}
