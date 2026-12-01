// Row 74 (specs/440): kill-set for the three computed getters of
// `lib/src/model.dart` (7 mutants). Pure data — no logic elsewhere in the
// file, so no source-text assertions are needed.
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/model.dart';

FreezedField _field(String name, String type) =>
    FreezedField(name: name, type: type, isRequired: true);

FreezedClassModel _model({
  List<FreezedField> fields = const [],
  List<UnionVariant> variants = const [],
  bool isUnfreezed = false,
  List<ManualItem> manualItems = const [],
}) => FreezedClassModel(
  name: 'Subject',
  filePath: '/abs/subject.dart',
  typeParameters: const [],
  fields: fields,
  variants: variants,
  hasFromJson: false,
  hasToJson: false,
  isUnfreezed: isUnfreezed,
  manualItems: manualItems,
  spanStart: 0,
  spanEnd: 10,
);

ManualItem _manual() => const ManualItem(
  filePath: '/abs/subject.dart',
  line: 1,
  construct: 'Foo()',
  reason: 'needs hand attention',
);

void main() {
  group('FreezedClassModel.isUnion', () {
    test('false without variants, true with one', () {
      expect(_model().isUnion, isFalse);
      expect(
        _model(
          variants: const [
            UnionVariant(className: 'Ok', factoryName: 'ok', fields: []),
          ],
        ).isUnion,
        isTrue,
      );
    });
  });

  group('FreezedClassModel.isMigratable', () {
    test('clean freezed class is migratable', () {
      expect(_model().isMigratable, isTrue);
    });

    test('unfreezed alone blocks migration', () {
      expect(_model(isUnfreezed: true).isMigratable, isFalse);
    });

    test('manual items alone block migration', () {
      expect(_model(manualItems: [_manual()]).isMigratable, isFalse);
    });

    test('unfreezed plus manual items block migration', () {
      expect(
        _model(isUnfreezed: true, manualItems: [_manual()]).isMigratable,
        isFalse,
      );
    });
  });

  group('FreezedClassModel.hasStringId', () {
    test('id typed String is the aggregate-root signal', () {
      expect(_model(fields: [_field('id', 'String')]).hasStringId, isTrue);
    });

    test('no fields means no id', () {
      expect(_model().hasStringId, isFalse);
    });

    test('id with a non-String type does not count', () {
      expect(
        _model(
          fields: [_field('id', 'int'), _field('name', 'String')],
        ).hasStringId,
        isFalse,
      );
    });

    test('a String field that is not named id does not count', () {
      expect(
        _model(
          fields: [_field('name', 'String'), _field('label', 'String')],
        ).hasStringId,
        isFalse,
      );
    });
  });

  group('constructor defaults', () {
    test('dialect defaults to freezed and extra lists default empty', () {
      final model = _model();
      expect(model.dialect, ModelDialect.freezed);
      expect(model.enumMembers, isEmpty);
      expect(model.enumMemberDocs, isEmpty);
      expect(model.informationalItems, isEmpty);
      expect(model.staticMethods, isEmpty);
      expect(model.docComment, isNull);
    });
  });
}
