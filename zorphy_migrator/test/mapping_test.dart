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
      expect(source, contains('final String id;'));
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

    test('an int id is an entity principal key, not a value', () {
      final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
        model(
          name: 'User',
          fields: const [
            FreezedField(name: 'id', type: 'int', isRequired: true),
          ],
        ),
      );

      expect(source, contains(r'@ZorphyEntity(principalKey: #id)'));
      expect(source, contains('final int id;'));
      expect(source, isNot(contains(r'@ZorphyValue()')));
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
      expect(source, contains('final T value;'));
    });
  });

  group('ZorphyRenderer.render — field annotations', () {
    test('a `@Default` alone moves into a const constructor, never a dead '
        '@JsonKey(defaultValue:)', () {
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

      expect(source, contains("this.role = 'guest'"));
      expect(source, contains('final String role;'));
      expect(source, isNot(contains('@JsonKey(defaultValue:')));
    });

    test('a collection-literal default is emitted as const (optional '
        'defaults must be constant)', () {
      final source = ZorphyRenderer(siblingClassNames: const {'User'}).render(
        model(
          name: 'User',
          fields: const [
            FreezedField(
              name: 'tags',
              type: 'List<String>',
              isRequired: false,
              defaultExpression: '[]',
            ),
          ],
        ),
      );

      // `this.tags = []` would not compile (an optional default must be a
      // constant expression); the renderer const-ifies the collection literal.
      expect(source, contains('this.tags = const []'));
      expect(source, isNot(contains('this.tags = []')));
    });

    test('a `@JsonKey` and a `@Default` keep one annotation, the default in '
        'the constructor', () {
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

      // The wire name rides the field; the default moves to the const
      // constructor — still exactly one `@JsonKey`, never a dead default.
      expect(source, contains("@JsonKey(name: 'r')"));
      expect(source, contains("this.role = 'guest'"));
      expect(source, isNot(contains('@JsonKey(defaultValue:')));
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

      expect(source, contains('/// A user.'));
      expect(source, contains('/// second line.'));
      expect(source, contains('/// the identity'));
      expect(source, isNot(contains('///- ')));
    });
  });

  group('ZorphyRenderer.render — unions', () {
    FreezedClassModel union({String? docComment}) => FreezedClassModel(
      name: 'Result',
      filePath: '/x/result.dart',
      typeParameters: const [],
      fields: const [],
      docComment: docComment,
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

    test('the root carries the union class doc comment', () {
      final source = ZorphyRenderer().render(
        union(docComment: '///- A result.'),
      );

      expect(source, contains('/// A result.'));
    });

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

      expect(source, contains("@JsonKey(name: 'c')"));
      expect(source, contains('this.code = 0'));
      expect(source, contains('final int code;'));
      expect(source, isNot(contains('@JsonKey(defaultValue:')));
    });
  });

  group('ZorphyRenderer.render — exchangeable dialect', () {
    test('a value object drops the codegen `_` suffix in sibling types', () {
      final source = ZorphyRenderer(siblingClassNames: const {'URLRequest'})
          .render(
            exchangeable(
              name: 'URLResponse',
              docComment: '///- A response.',
              fields: const [
                FreezedField(
                  name: 'request',
                  type: 'URLRequest_',
                  isRequired: true,
                  docComment: '/// what was asked',
                ),
              ],
            ),
          );

      expect(source, contains('final URLRequest request;'));
      expect(source, isNot(contains('URLRequest_')));
      expect(source, contains(r'abstract class $URLResponse'));
      // The class doc rides the archetype and the field doc its field, both
      // normalized to the working `/// X` form (leading space preserved).
      expect(source, contains('/// A response.'));
      expect(source, contains('/// what was asked'));
      expect(source, isNot(contains('///- ')));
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
        docComment: '///- How fast to go.',
        dialect: ModelDialect.exchangeableEnum,
        enumMembers: ['Fast', 'Slow', 'Auto'],
        enumMemberDocs: [null, '/// prefers fewer requests', null],
      );
      final rendered = ZorphyRenderer().render(source);

      expect(rendered, contains('enum Mode {'));
      expect(rendered, contains('/// How fast to go.'));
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

    test('an exchangeable field default moves into the const constructor, '
        'never a dead `@JsonKey(defaultValue:)`', () {
      final source = ZorphyRenderer().render(
        exchangeable(
          fields: const [
            FreezedField(name: 'url', type: 'String', isRequired: true),
            FreezedField(
              name: 'decode',
              type: 'bool',
              isRequired: false,
              defaultExpression: 'false',
            ),
          ],
        ),
      );

      // The default rides the constructor; the field is a plain final with
      // no dead @JsonKey(defaultValue:) annotation.
      expect(source, contains('this.decode = false'));
      expect(source, contains('final bool decode;'));
      expect(source, isNot(contains('@JsonKey(defaultValue:')));
    });

    test('a nullable function-typed parameter keeps its `?`', () {
      final source = ZorphyRenderer().render(
        exchangeable(
          staticMethods: const [
            '  static URLRequest_ build(String decode(int x)?) {\n'
                '    return URLRequest_();\n'
                '  }',
          ],
        ),
      );

      // `p.type` is only the callback's return type; the `?` lives on the
      // function-typed suffix and must ride the reconstructed type.
      expect(source, contains('String Function(int x)? decode'));
    });

    test('a factory body string literal keeps the old name verbatim', () {
      final source = ZorphyRenderer().render(
        exchangeable(
          staticMethods: const [
            '  static URLRequest_ tagged() {\n'
                "    return URLRequest_(tag: 'URLRequest_');\n"
                '  }',
          ],
        ),
      );

      // Re-pointing `URLRequest_` is for identifier positions only: the
      // literal is matched as a whole by the string alternative and left
      // untouched.
      expect(source, contains("'URLRequest_'"));
    });

    test('a `///` line after the signature stays in the body', () {
      final source = ZorphyRenderer().render(
        exchangeable(
          staticMethods: const [
            '  /// the factory\n'
                '  static URLRequest_ make() {\n'
                '    /// body note\n'
                '    return URLRequest_();\n'
                '  }',
          ],
        ),
      );

      expect(source, contains('/// the factory'));
      expect(source, contains('/// body note'));
      expect(
        source.indexOf('/// body note'),
        greaterThan(source.indexOf('static URLRequest make()')),
        reason:
            'only leading doc lines are hoisted; a post-signature '
            '`///` line belongs to the preserved body',
      );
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

    // A malformed (truncated) static factory parses to a holder with no
    // method declaration: the fix skips it with a diagnostic instead of
    // throwing StateError, while a valid factory still renders.
    test('a malformed static factory is skipped without throwing and valid'
        ' ones survive', () {
      final source = ZorphyRenderer().render(
        exchangeable(
          name: 'URLRequest',
          fields: const [
            FreezedField(name: 'url', type: 'String', isRequired: true),
          ],
          staticMethods: const [
            '  static URLRequest_ good() {\n    return URLRequest_();\n  }',
            'static URLRequest_ truncated', // no body: malformed declaration
          ],
        ),
      );

      expect(source, contains('static URLRequest good()'));
      expect(source, isNot(contains('static URLRequest truncated')));
    });

    // The malformed and empty factories are skipped and recorded as
    // structured diagnostics; the valid one still renders.
    test('a skipped static factory records a structured diagnostic', () {
      final renderer = ZorphyRenderer();
      final source = renderer.render(
        exchangeable(
          name: 'URLRequest',
          fields: const [
            FreezedField(name: 'url', type: 'String', isRequired: true),
          ],
          staticMethods: const [
            'static URLRequest_ truncated', // malformed: no body
            '', // empty declaration
            '  static URLRequest_ good() {\n    return URLRequest_();\n  }',
          ],
        ),
      );

      // Both the malformed and the empty factory are skipped, each with a
      // diagnostic naming the class and the snippet.
      expect(renderer.warnings, hasLength(2));
      expect(renderer.warnings.first, contains('URLRequest'));
      expect(renderer.warnings.first, contains('skipped static factory'));
      // The valid factory still renders; the skipped ones do not appear.
      expect(source, contains('static URLRequest good()'));
      expect(source, isNot(contains('truncated')));
    });

    // A malformed factory whose source exceeds the 120-char snippet budget is
    // truncated with an ellipsis in the diagnostic (#1588).
    test('a skipped factory with a long source truncates the snippet', () {
      final renderer = ZorphyRenderer();
      final longMalformed =
          'static URLRequest_ '
          'aVeryLongFactoryMethodNameThatDefinitelyExceedsOneHundredTwenty'
          'CharactersInTotalLengthAndThenSomeMoreToBeSure truncated';
      renderer.render(
        exchangeable(
          name: 'URLRequest',
          fields: const [
            FreezedField(name: 'url', type: 'String', isRequired: true),
          ],
          staticMethods: [longMalformed],
        ),
      );

      expect(renderer.warnings, hasLength(1));
      final warning = renderer.warnings.single;
      expect(warning, contains('skipped static factory'));
      // The snippet in the diagnostic is truncated to 120 chars + ellipsis.
      expect(warning, contains('…'));
    });
  });
}
