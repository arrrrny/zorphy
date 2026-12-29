import 'package:test/test.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Pairs with `lib/src/model.dart` (AGENTS.md §3.9, issue #1118).
///
/// The model types carry the migrator's decisions: what is migratable, what
/// is a union, and what counts as an aggregate root.
void main() {
  FreezedClassModel model({
    bool isUnfreezed = false,
    List<ManualItem> manualItems = const [],
    List<FreezedField> fields = const [],
    List<UnionVariant> variants = const [],
    List<String> typeParameters = const [],
  }) => FreezedClassModel(
    name: 'User',
    filePath: '/tmp/user.dart',
    typeParameters: typeParameters,
    fields: fields,
    variants: variants,
    hasFromJson: false,
    hasToJson: false,
    isUnfreezed: isUnfreezed,
    manualItems: manualItems,
    spanStart: 0,
    spanEnd: 10,
  );

  group('FreezedField', () {
    test('keeps its declared shape and optional pieces', () {
      const field = FreezedField(
        name: 'name',
        type: 'String',
        isRequired: true,
        defaultExpression: "'anonymous'",
        jsonKeyAnnotations: ["@JsonKey(name: 'n')"],
        docComment: '/// the name',
      );
      expect(field.name, 'name');
      expect(field.type, 'String');
      expect(field.isRequired, isTrue);
      expect(field.defaultExpression, "'anonymous'");
      expect(field.jsonKeyAnnotations, ["@JsonKey(name: 'n')"]);
      expect(field.docComment, '/// the name');
    });

    test('optional pieces default to empty', () {
      const field = FreezedField(name: 'id', type: 'int', isRequired: false);
      expect(field.defaultExpression, isNull);
      expect(field.jsonKeyAnnotations, isEmpty);
      expect(field.docComment, isNull);
    });
  });

  group('UnionVariant', () {
    test('carries the redirect class, factory name and fields', () {
      const variant = UnionVariant(
        className: 'Ok',
        factoryName: 'ok',
        fields: [FreezedField(name: 'value', type: 'int', isRequired: true)],
      );
      expect(variant.className, 'Ok');
      expect(variant.factoryName, 'ok');
      expect(variant.fields.single.name, 'value');
    });
  });

  group('ManualItem', () {
    test('records where and why a construct needs a human', () {
      const item = ManualItem(
        filePath: '/tmp/user.dart',
        line: 7,
        construct: 'User.custom',
        reason: 'custom method',
      );
      expect(item.filePath, '/tmp/user.dart');
      expect(item.line, 7);
      expect(item.construct, 'User.custom');
      expect(item.reason, 'custom method');
    });
  });

  group('ModelDialect', () {
    test('names the three source dialects', () {
      expect(ModelDialect.values, [
        ModelDialect.freezed,
        ModelDialect.exchangeableObject,
        ModelDialect.exchangeableEnum,
      ]);
    });
  });

  group('FreezedClassModel', () {
    test('defaults describe a freezed model with no extras', () {
      final value = model();
      expect(value.dialect, ModelDialect.freezed);
      expect(value.enumMembers, isEmpty);
      expect(value.enumMemberDocs, isEmpty);
      expect(value.informationalItems, isEmpty);
      expect(value.staticMethods, isEmpty);
      expect(value.docComment, isNull);
    });

    test('isUnion follows variants', () {
      expect(model().isUnion, isFalse);
      expect(
        model(
          variants: const [
            UnionVariant(className: 'Ok', factoryName: 'ok', fields: []),
          ],
        ).isUnion,
        isTrue,
      );
    });

    test('isMigratable requires no manual items and a mutable dialect', () {
      expect(model().isMigratable, isTrue);
      expect(model(isUnfreezed: true).isMigratable, isFalse);
      expect(
        model(
          manualItems: const [
            ManualItem(
              filePath: '/tmp/user.dart',
              line: 1,
              construct: 'User',
              reason: 'why',
            ),
          ],
        ).isMigratable,
        isFalse,
      );
    });

    test('informational items do not block migration', () {
      final value = FreezedClassModel(
        name: 'User',
        filePath: '/tmp/user.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        informationalItems: const [
          ManualItem(
            filePath: '/tmp/user.dart',
            line: 1,
            construct: 'wire',
            reason: 'consumer glue',
          ),
        ],
        spanStart: 0,
        spanEnd: 10,
      );
      expect(value.isMigratable, isTrue);
      expect(value.informationalItems, hasLength(1));
    });

    test('hasEntityId is the aggregate-root signal (issue #1459)', () {
      expect(
        model(
          fields: const [
            FreezedField(name: 'id', type: 'String', isRequired: true),
          ],
        ).hasEntityId,
        isTrue,
      );
      // An int id is handled as an entity key too (was incorrectly false).
      expect(
        model(
          fields: const [
            FreezedField(name: 'id', type: 'int', isRequired: true),
          ],
        ).hasEntityId,
        isTrue,
      );
      // A generic class is excluded even with a String id (ZORPHY_E009).
      expect(
        model(
          typeParameters: const ['T'],
          fields: const [
            FreezedField(name: 'id', type: 'String', isRequired: true),
            FreezedField(name: 'value', type: 'T', isRequired: true),
          ],
        ).hasEntityId,
        isFalse,
      );
      expect(model().hasEntityId, isFalse);
    });
  });
}
