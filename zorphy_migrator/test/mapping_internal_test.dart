import 'package:dart_style/dart_style.dart';
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/mapping.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Pairs with `lib/src/mapping_internal.dart` (AGENTS.md §3.9): the single
/// `_emit` pass that assembles the code_builder specs into formatted Dart.
void main() {
  FreezedClassModel model(String name, List<FreezedField> fields) =>
      FreezedClassModel(
        name: name,
        filePath: '/x/$name.dart',
        typeParameters: const [],
        fields: fields,
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 0,
      );

  test('render returns format-stable code with no trailing newline', () {
    final source = ZorphyRenderer(siblingClassNames: const {'Address'}).render(
      model('Address', const [
        FreezedField(name: 'street', type: 'String', isRequired: true),
        FreezedField(name: 'city', type: 'String', isRequired: false),
      ]),
    );
    expect(source, contains('@ZorphyValue()'));
    expect(source, isNot(endsWith('\n')));
    expect(source.trimLeft(), source, reason: 'no leading blank lines');
    expect(
      DartFormatter(languageVersion: DartFormatter.latestLanguageVersion)
          .format(source)
          .trimRight(),
      source,
      reason: 'the emitted fragment is already dart-format clean',
    );
  });

  test('indentation is normalized by the formatter pass', () {
    final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
      model('User', const [
        FreezedField(name: 'id', type: 'String', isRequired: true),
      ]),
    );
    expect(
      source.split('\n').any((l) => l.contains('  final String id;')),
      isTrue,
    );
    expect(source, isNot(contains('\n\n\n')));
  });
}
