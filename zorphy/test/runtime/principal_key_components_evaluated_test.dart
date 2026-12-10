import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ZorphyEntity.principalKeyComponents (issue #843)', () {
    test('no declared key is the empty list, and it is the canonical one', () {
      const noKey = ZorphyEntity();
      expect(noKey.principalKeyComponents, isEmpty);
      // The `null` arm returns a `const` list, so two declarations share the
      // one instance instead of allocating per call.
      expect(
        identical(
          const ZorphyEntity().principalKeyComponents,
          const ZorphyEntity().principalKeyComponents,
        ),
        isTrue,
        reason: 'the null arm returns the canonical const empty list',
      );
    });

    test('a single symbol is a one-component list, not an empty one', () {
      const single = ZorphyEntity(principalKey: #id);
      expect(single.principalKeyComponents, <Symbol>[#id]);
    });

    test('an ordered list keeps declaration order', () {
      const composite = ZorphyEntity(principalKey: [#sellerId, #sku]);
      expect(composite.principalKeyComponents, <Symbol>[#sellerId, #sku]);
      expect(
        composite.principalKeyComponents,
        isNot(<Symbol>[#sku, #sellerId]),
        reason: 'identity order is the order the caller declared',
      );
    });

    test('a composite list is copied to an unmodifiable view', () {
      final declared = <Symbol>[#sellerId, #sku];
      final components = ZorphyEntity(principalKey: declared)
          .principalKeyComponents;

      expect(components, <Symbol>[#sellerId, #sku]);
      // The caller's list is never handed back: the getter wraps a copy, so a
      // later mutation of `declared` cannot rewrite an identity already read.
      expect(components, isNot(same(declared)));
      expect(() => components.add(#variantId), throwsUnsupportedError);
    });

    test('any other shape is an ArgumentError naming principalKey', () {
      final malformed = ZorphyEntity(principalKey: 'sellerId,sku');
      expect(
        () => malformed.principalKeyComponents,
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'principalKey'),
        ),
      );
    });
  });
}
