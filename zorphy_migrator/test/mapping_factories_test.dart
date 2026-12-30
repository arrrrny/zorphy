import 'package:test/test.dart';
import 'package:zorphy_migrator/src/mapping.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Pair for `zorphy_migrator/lib/src/mapping_factories.dart`
/// (test pairing rule 9): the preserved static-factory rendering
/// (`_parseStaticFactory`) and the `@JsonKey` annotation expression
/// (`_annotationExpression`) relocated into this part under #1581, exercised
/// through the public `ZorphyRenderer.render`.
FreezedClassModel _exchangeable(List<String> staticMethods) =>
    FreezedClassModel(
      name: 'URLRequest',
      filePath: '/x/URLRequest.dart',
      typeParameters: const [],
      fields: const [
        FreezedField(name: 'url', type: 'String', isRequired: true),
      ],
      variants: const [],
      hasFromJson: false,
      hasToJson: false,
      isUnfreezed: false,
      manualItems: const [],
      spanStart: 0,
      spanEnd: 0,
      docComment: null,
      dialect: ModelDialect.exchangeableObject,
      staticMethods: staticMethods,
    );

void main() {
  test('a preserved static factory is re-pointed and its body kept '
      '(_parseStaticFactory)', () {
    final source = ZorphyRenderer().render(
      _exchangeable([
        '  static Future<URLRequest_> fetch(String url, '
            '{bool decode = false}) async {\n'
            '    return URLRequest_(url);\n'
            '  }',
      ]),
    );

    expect(
      source,
      contains(
        'static Future<URLRequest> fetch(String url, {bool decode = false}) '
        'async {',
      ),
    );
    expect(source, contains('return URLRequest(url);'));
    expect(source, isNot(contains('URLRequest_')));
  });

  test('a preserved @JsonKey annotation on a factory is carried verbatim '
      '(_annotationExpression)', () {
    final source = ZorphyRenderer().render(
      _exchangeable([
        '  @JsonKey(name: "x")\n'
            '  static URLRequest_ make() {\n'
            '    return URLRequest_();\n'
            '  }',
      ]),
    );

    expect(source, contains(r'@JsonKey(name: "x")'));
    expect(source, contains('static URLRequest make()'));
    expect(source, isNot(contains('URLRequest_')));
  });
}
