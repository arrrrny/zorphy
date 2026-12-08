import 'package:test/test.dart';
import 'package:zorphy_migrator/src/mapping.dart';
import 'package:zorphy_migrator/src/model.dart';

/// A migratable freezed model with the given [fields].
FreezedClassModel model({
  String name = 'Address',
  List<FreezedField> fields = const [],
  List<String> typeParameters = const [],
  String? docComment,
}) => FreezedClassModel(
  name: name,
  filePath: '/x/$name.dart',
  typeParameters: typeParameters,
  fields: fields,
  variants: const [],
  hasFromJson: false,
  hasToJson: false,
  isUnfreezed: false,
  manualItems: const [],
  spanStart: 0,
  spanEnd: 0,
  docComment: docComment,
);

/// An exchangeable-dialect model (custom codegen annotations).
FreezedClassModel exchangeable({
  String name = 'URLRequest',
  List<FreezedField> fields = const [],
  List<String> staticMethods = const [],
  String? docComment,
}) => FreezedClassModel(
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
  docComment: docComment,
  dialect: ModelDialect.exchangeableObject,
  staticMethods: staticMethods,
);

void main() {
  group('ZorphyRenderer.convertType', () {
    test('leaves the type alone when no sibling class is being migrated', () {
      expect(ZorphyRenderer().convertType('List<Address>'), 'List<Address>');
      expect(
        ZorphyRenderer(siblingClassNames: const {}).convertType('Address'),
        'Address',
      );
    });

    test('prefixes a sibling reference with `\$`', () {
      final renderer = ZorphyRenderer(siblingClassNames: const {'Address'});
      expect(renderer.convertType('Address'), r'$Address');
    });

    test('keeps nullability around the prefixed reference', () {
      final renderer = ZorphyRenderer(siblingClassNames: const {'Address'});
      expect(renderer.convertType('Address?'), r'$Address?');
    });

    test('rewrites nested generics and every sibling they mention', () {
      final renderer = ZorphyRenderer(
        siblingClassNames: const {'CartItem', 'Address'},
      );
      expect(
        renderer.convertType('Map<String, List<CartItem>>'),
        r'Map<String, List<$CartItem>>',
      );
      expect(renderer.convertType('List<Address>?'), r'List<$Address>?');
    });

    test('a name only matches as a whole word, never inside another', () {
      // `Address` must not rewrite `ShippingAddress` or `AddressBook`.
      final renderer = ZorphyRenderer(siblingClassNames: const {'Address'});
      expect(renderer.convertType('ShippingAddress'), 'ShippingAddress');
      expect(renderer.convertType('AddressBook'), 'AddressBook');
    });

    test('an already-prefixed reference is not prefixed twice', () {
      final renderer = ZorphyRenderer(siblingClassNames: const {'Address'});
      expect(renderer.convertType(r'$Address'), r'$Address');
      expect(renderer.convertType(r'List<$Address>'), r'List<$Address>');
    });

    test(r'a `$` in the class name is escaped, so it still matches', () {
      // `$` is a regexp end-of-input anchor unless escaped: an unescaped name
      // turns `Foo$` into `Foo$`, which matches nothing and drops the rewrite.
      final renderer = ZorphyRenderer(siblingClassNames: const {'Foo\$'});
      expect(renderer.convertType(r'Foo$'), r'$Foo$');
      expect(renderer.convertType(r'List<Foo$>?'), r'List<$Foo$>?');
    });

    test(r'a `$`-named sibling does not match inside a longer identifier', () {
      // `Foo$$Bar` is a different identifier from `Foo$`: the right boundary
      // has to reject a following `$` as well as a word character, otherwise
      // the reference is rewritten in part (`$Foo$$Bar`).
      final renderer = ZorphyRenderer(siblingClassNames: const {'Foo\$'});
      expect(renderer.convertType(r'Foo$$Bar'), r'Foo$$Bar');
      expect(renderer.convertType(r'List<Foo$$Bar>?'), r'List<Foo$$Bar>?');
    });

    test(r'a `$`-prefixed sibling rewrites once, never the replacement', () {
      // Replacing sibling by sibling rescans the text the previous pass wrote:
      // with both `Foo` and `$Foo` migrated, an original `Foo` became `$Foo`
      // and was then re-matched as a `$Foo` reference, i.e. `$$Foo`.
      for (final siblings in const [
        {'Foo', r'$Foo'},
        {r'$Foo', 'Foo'},
      ]) {
        final renderer = ZorphyRenderer(siblingClassNames: siblings);
        expect(renderer.convertType('Foo'), r'$Foo');
        expect(renderer.convertType(r'List<Foo>?'), r'List<$Foo>?');
        // An original `$Foo` reference is still prefixed, once.
        expect(renderer.convertType(r'$Foo'), r'$$Foo');
      }
    });
  });

  group('ZorphyRenderer.render — plain classes', () {
    test('a `String id` field makes the class an entity with that key', () {
      final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
        model(
          name: 'User',
          fields: const [
            FreezedField(name: 'id', type: 'String', isRequired: true),
          ],
        ),
      );

      expect(source, contains(r'@ZorphyEntity(principalKey: #id)'));
      expect(source, contains(r'abstract class $User'));
      expect(source, contains('String get id;'));
      expect(source, isNot(contains(r'@ZorphyValue()')));
    });

    test(
      'a non-`id` `String` field (any other name) is not a principal key',
      () {
        final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
          model(
            name: 'User',
            fields: const [
              FreezedField(name: 'name', type: 'String', isRequired: true),
              FreezedField(name: 'nickname', type: 'String', isRequired: false),
            ],
          ),
        );

        expect(source, contains(r'@ZorphyValue()'));
        expect(source, isNot(contains('principalKey')));
      },
    );

    test('a class whose id is not a String is a value, not an entity', () {
      final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
        model(
          name: 'User',
          fields: const [
            FreezedField(name: 'id', type: 'int', isRequired: true),
          ],
        ),
      );

      expect(source, contains(r'@ZorphyValue()'));
      expect(source, isNot(contains('principalKey')));
    });

    test('type parameters are carried onto the `\$` class', () {
      final source = ZorphyRenderer(siblingClassNames: const {'Box'}).render(
        model(
          name: 'Box',
          typeParameters: const ['T'],
          fields: const [
            FreezedField(name: 'value', type: 'T', isRequired: true),
          ],
        ),
      );

      expect(source, contains(r'abstract class $Box<T>'));
      expect(source, contains('T get value;'));
    });
  });

  group('ZorphyRenderer.render — field annotations', () {
    test('a `@Default` alone becomes `@JsonKey(defaultValue: …)`', () {
      final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
        model(
          name: 'User',
          fields: const [
            FreezedField(
              name: 'role',
              type: 'String',
              isRequired: false,
              defaultExpression: "'guest'",
            ),
          ],
        ),
      );

      expect(source, contains("@JsonKey(defaultValue: 'guest')"));
      expect(source, contains('String get role;'));
    });

    test('a `@JsonKey` and a `@Default` merge into ONE annotation', () {
      final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
        model(
          name: 'User',
          fields: const [
            FreezedField(
              name: 'role',
              type: 'String',
              isRequired: false,
              defaultExpression: "'guest'",
              jsonKeyAnnotations: ["@JsonKey(name: 'r')"],
            ),
          ],
        ),
      );

      // The wire name is preserved AND the default is folded in — one
      // annotation, never two competing `@JsonKey`s.
      expect(source, contains("@JsonKey(defaultValue: 'guest', name: 'r')"));
      expect(RegExp('@JsonKey\\(').allMatches(source), hasLength(1));
    });

    test('field and class doc comments are carried, `///- ` normalized', () {
      final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
        model(
          name: 'User',
          docComment: '///- A user.\n/// second line.',
          fields: const [
            FreezedField(
              name: 'id',
              type: 'String',
              isRequired: true,
              docComment: '/// the identity',
            ),
          ],
        ),
      );

      expect(source, contains('///A user.'));
      expect(source, contains('///second line.'));
      expect(source, contains('/// the identity'));
      expect(source, isNot(contains('///- ')));
    });
  });

  group('ZorphyRenderer.render — unions', () {
    FreezedClassModel union() => FreezedClassModel(
      name: 'Result',
      filePath: '/x/result.dart',
      typeParameters: const [],
      fields: const [],
      variants: const [
        UnionVariant(
          className: 'Ok',
          factoryName: 'ok',
          fields: [
            FreezedField(name: 'value', type: 'Address', isRequired: true),
          ],
        ),
        UnionVariant(
          className: 'Err',
          factoryName: 'err',
          fields: [
            FreezedField(name: 'message', type: 'String', isRequired: true),
          ],
        ),
      ],
      hasFromJson: false,
      hasToJson: false,
      isUnfreezed: false,
      manualItems: const [],
      spanStart: 0,
      spanEnd: 0,
    );

    test(
      'the root is a `@ZorphyUnion()` with one redirecting factory each',
      () {
        final source = ZorphyRenderer(siblingClassNames: const {'Address'})
            .render(union());

        expect(source, contains(r'@ZorphyUnion()'));
        expect(source, contains(r'abstract class $$Result'));
        expect(source, contains(r'factory $$Result.ok('));
        expect(source, contains(r'factory $$Result.err('));
        expect(source, contains(r'= $Ok;'));
        expect(source, contains(r'= $Err;'));
      },
    );

    test(
      'each variant is a concrete `@ZorphyValue()` implementing the root',
      () {
        final source = ZorphyRenderer(siblingClassNames: const {'Address'})
            .render(union());

        expect(source, contains(r'@ZorphyValue()'));
        expect(source, contains(r'class $Ok implements $$Result'));
        expect(source, contains(r'class $Err implements $$Result'));
        expect(source, contains(r'final $Address value;'));
        expect(source, contains('final String message;'));
      },
    );

    test('variant fields keep their `@JsonKey` and `@Default`', () {
      final source = ZorphyRenderer(siblingClassNames: const {'Address'})
          .render(
            FreezedClassModel(
              name: 'Result',
              filePath: '/x/result.dart',
              typeParameters: const [],
              fields: const [],
              variants: const [
                UnionVariant(
                  className: 'Ok',
                  factoryName: 'ok',
                  fields: [
                    FreezedField(
                      name: 'code',
                      type: 'int',
                      isRequired: false,
                      defaultExpression: '0',
                      jsonKeyAnnotations: ["@JsonKey(name: 'c')"],
                    ),
                  ],
                ),
              ],
              hasFromJson: false,
              hasToJson: false,
              isUnfreezed: false,
              manualItems: const [],
              spanStart: 0,
              spanEnd: 0,
            ),
          );

      expect(source, contains("@JsonKey(defaultValue: 0, name: 'c')"));
      expect(source, contains('final int code;'));
    });
  });

  group('ZorphyRenderer.render — exchangeable dialect', () {
    test('a value object drops the codegen `_` suffix in sibling types', () {
      final source = ZorphyRenderer(siblingClassNames: const {'URLRequest'})
          .render(
            exchangeable(
              name: 'URLResponse',
              fields: const [
                FreezedField(
                  name: 'request',
                  type: 'URLRequest_',
                  isRequired: true,
                ),
              ],
            ),
          );

      expect(source, contains('URLRequest get request;'));
      expect(source, isNot(contains('URLRequest_')));
      expect(source, contains(r'abstract class $URLResponse'));
    });

    test('a class-based enum keeps member order and per-member docs', () {
      const source = FreezedClassModel(
        name: 'Mode',
        filePath: '/x/mode.dart',
        typeParameters: [],
        fields: [],
        variants: [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: [],
        spanStart: 0,
        spanEnd: 0,
        dialect: ModelDialect.exchangeableEnum,
        enumMembers: ['Fast', 'Slow', 'Auto'],
        enumMemberDocs: [null, '/// prefers fewer requests', null],
      );
      final rendered = ZorphyRenderer().render(source);

      expect(rendered, contains('enum Mode {'));
      expect(
        rendered.indexOf('Fast') < rendered.indexOf('Slow'),
        isTrue,
        reason: 'declaration order is the old wire order',
      );
      expect(rendered.indexOf('Slow') < rendered.indexOf('Auto'), isTrue);
      // The doc rides on `Slow` only, the member that carried one.
      expect(rendered, contains('/// prefers fewer requests'));
      expect(
        RegExp('prefers fewer requests').allMatches(rendered),
        hasLength(1),
      );
    });

    test('a preserved static factory keeps its params, default and async'
        ' modifier', () {
      final source = ZorphyRenderer().render(
        exchangeable(
          name: 'URLRequest',
          fields: const [
            FreezedField(name: 'url', type: 'String', isRequired: true),
          ],
          // One member's source, newlines included — that is the shape the
          // detector captures, and the shape `_parseStaticFactory` reparses.
          staticMethods: const [
            '  static Future<URLRequest_> fetch(String url, '
                '{bool decode = false}) async {\n'
                '    return URLRequest_(url);\n'
                '  }',
          ],
        ),
      );

      // The whole signature: the default clause and `async` are separate
      // branches in `_parseStaticFactory`, so asserting the parameter *names*
      // lets either one be dropped unobserved.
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

    test('a static getter stays a getter, not a method', () {
      final source = ZorphyRenderer().render(
        exchangeable(
          name: 'URLRequest',
          fields: const [
            FreezedField(name: 'url', type: 'String', isRequired: true),
          ],
          staticMethods: const [
            r'  static URLRequest_ get empty => URLRequest_("");',
          ],
        ),
      );

      expect(source, contains('static URLRequest get empty =>'));
      expect(source, isNot(contains('URLRequest get empty()')));
    });
  });
}
