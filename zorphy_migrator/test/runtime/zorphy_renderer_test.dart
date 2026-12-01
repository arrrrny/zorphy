import 'package:test/test.dart';
import 'package:zorphy_migrator/src/mapping.dart';
import 'package:zorphy_migrator/src/model.dart';

FreezedField _f(
  String name,
  String type, {
  bool required = true,
  String? defaultExpression,
  List<String> jsonKeys = const [],
  String? doc,
}) {
  return FreezedField(
    name: name,
    type: type,
    isRequired: required,
    defaultExpression: defaultExpression,
    jsonKeyAnnotations: jsonKeys,
    docComment: doc,
  );
}

FreezedClassModel _plain({
  String name = 'Account',
  List<FreezedField> fields = const [],
  String? doc,
  List<String> typeParameters = const [],
}) {
  return FreezedClassModel(
    name: name,
    filePath: 'lib/in.dart',
    typeParameters: typeParameters,
    fields: fields,
    variants: const [],
    hasFromJson: false,
    hasToJson: false,
    isUnfreezed: false,
    manualItems: const [],
    spanStart: 0,
    spanEnd: 1,
    docComment: doc,
  );
}

FreezedClassModel _union(
  String name,
  List<UnionVariant> variants, {
  String? doc,
}) {
  return FreezedClassModel(
    name: name,
    filePath: 'lib/in.dart',
    typeParameters: const [],
    fields: const [],
    variants: variants,
    hasFromJson: false,
    hasToJson: false,
    isUnfreezed: false,
    manualItems: const [],
    spanStart: 0,
    spanEnd: 1,
    docComment: doc,
  );
}

void main() {
  group('convertType', () {
    test('empty sibling set is identity', () {
      expect(
        ZorphyRenderer().convertType('List<CartItem>?'),
        'List<CartItem>?',
      );
    });

    test('siblings get \$ prefix inside generics and nullables', () {
      final r = ZorphyRenderer(siblingClassNames: {'CartItem', 'Address'});
      expect(r.convertType('List<CartItem?>?'), r'List<$CartItem?>?');
      expect(r.convertType('Address'), r'$Address');
    });

    test('boundary chars are literal-backslash artifacts (pinned)', () {
      // NOTE (pinned, not fixed): the source `(?<![\\\$\w])$name(?![\w])`
      // collapses at the Dart-string level to `(?<![\$w])Foo(?![w])` — `\w`
      // is not a Dart escape, so it degrades to `w`. A mid-word sibling
      // mention therefore DOES get prefixed; only a preceding `$` (already
      // migrated) or a following literal `w` suppresses the match. A
      // behavior fix is separate work from this campaign.
      final r = ZorphyRenderer(siblingClassNames: {'Foo'});
      expect(r.convertType(r'$Foo'), r'$Foo');
      expect(r.convertType('FooBar'), r'$FooBar');
      expect(r.convertType('myFoo'), r'my$Foo');
      expect(r.convertType('Foo_x'), r'$Foo_x');
      expect(r.convertType('xFoo'), r'x$Foo');
      expect(r.convertType('Foow'), 'Foow');
    });
  });

  group('plain class rendering', () {
    test('String id field selects the entity principalKey annotation', () {
      final out = ZorphyRenderer().render(_plain(fields: [_f('id', 'String')]));
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@ZorphyValue()')));
      expect(out, contains('abstract class \$Account {'));
      expect(out, contains('String get id;'));
    });

    test('non-String id still renders ZorphyValue', () {
      final out = ZorphyRenderer().render(_plain(fields: [_f('id', 'int')]));
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('ZorphyEntity')));
    });

    test('class doc comment is sanitized onto the class', () {
      final out = ZorphyRenderer().render(
        _plain(doc: '/// Holds an account\n///- owner only'),
      );
      expect(out, contains('///Holds an account'));
      expect(out, contains('///owner only'));
      expect(out, isNot(contains('/// Holds')));
    });

    test('defaultExpression becomes a standalone JsonKey defaultValue', () {
      final out = ZorphyRenderer().render(
        _plain(fields: [_f('count', 'int', defaultExpression: '0')]),
      );
      expect(out, contains('@JsonKey(defaultValue: 0)'));
      expect(out, contains('int get count;'));
    });

    test('default merges into an existing JsonKey first', () {
      final out = ZorphyRenderer().render(
        _plain(
          fields: [
            _f(
              'priority',
              'int',
              defaultExpression: '3',
              jsonKeys: ["@JsonKey(name: 'priority_wire')"],
            ),
          ],
        ),
      );
      expect(out, contains("@JsonKey(defaultValue: 3, name: 'priority_wire')"));
      expect(
        out,
        isNot(contains('@JsonKey(name: \'priority_wire\')\n  final')),
      );
    });

    test('jsonKey without default is preserved verbatim', () {
      final out = ZorphyRenderer().render(
        _plain(
          fields: [
            _f('label', 'String', jsonKeys: ["@JsonKey(name: 'l')"]),
          ],
        ),
      );
      expect(out, contains("@JsonKey(name: 'l')"));
      expect(out, isNot(contains('defaultValue')));
    });

    test('field doc comment rides the getter', () {
      final out = ZorphyRenderer().render(
        _plain(fields: [_f('v', 'int', doc: '///the value')]),
      );
      expect(out, contains('///the value'));
    });

    test('default merges into a JsonKey that is not the first annotation', () {
      // indexWhere finds the @JsonKey at index 1 (a non-JsonKey annotation
      // leads the list); `>= 0` must merge there, not only at index 0.
      final out = ZorphyRenderer().render(
        _plain(
          fields: [
            _f(
              'size',
              'int',
              defaultExpression: '5',
              jsonKeys: ['@Deprecated(\'old\')', "@JsonKey(name: 'n')"],
            ),
          ],
        ),
      );
      expect(out, contains("@JsonKey(defaultValue: 5, name: 'n')"));
      expect(out, contains('@Deprecated'));
    });

    test('type parameters are carried', () {
      final out = ZorphyRenderer().render(
        _plain(name: 'Box', typeParameters: ['T'], fields: [_f('value', 'T')]),
      );
      expect(out, contains('abstract class \$Box<T> {'));
      expect(out, contains('T get value;'));
    });
  });

  group('union rendering', () {
    final out = ZorphyRenderer(siblingClassNames: const {'Payload'}).render(
      _union('Result', const [
        UnionVariant(
          className: 'Ok',
          factoryName: 'ok',
          fields: [
            FreezedField(name: 'value', type: 'String', isRequired: true),
          ],
        ),
        UnionVariant(
          className: 'Err',
          factoryName: 'err',
          fields: [
            FreezedField(name: 'message', type: 'String', isRequired: true),
            FreezedField(name: 'code', type: 'int?', isRequired: true),
          ],
        ),
      ]),
    );

    test('root carries ZorphyUnion and redirecting factories', () {
      expect(out, contains('@ZorphyUnion()'));
      expect(out, contains('abstract class \$\$Result {'));
      expect(out, contains('factory \$\$Result.ok(String value) = \$Ok;'));
      expect(
        out,
        contains('factory \$\$Result.err(String message, int? code) = \$Err;'),
      );
    });

    test('variants are concrete ZorphyValue classes with const ctors', () {
      expect(out, contains('class \$Ok implements \$\$Result {'));
      expect(out, contains('const \$Ok(this.value);'));
      expect(out, contains('final String value;'));
      expect(out, contains('class \$Err implements \$\$Result {'));
      expect(out, contains('const \$Err(this.message, this.code);'));
    });
    test('root class doc comment is emitted', () {
      final docOut = ZorphyRenderer().render(
        _union('Maybe', const [
          UnionVariant(
            className: 'Just',
            factoryName: 'just',
            fields: [
              FreezedField(name: 'value', type: 'int', isRequired: true),
            ],
          ),
        ], doc: '///A maybe.'),
      );
      expect(docOut, contains('///A maybe.'));
      expect(docOut, contains('@ZorphyUnion()'));
    });
  });

  group('exchangeable dialect', () {
    test('value object converts sibling underscore types', () {
      final model = FreezedClassModel(
        name: 'NavigationAction',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: [_f('request', 'URLRequest_', required: false)],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableObject,
      );
      final out = ZorphyRenderer(
        siblingClassNames: const {'URLRequest'},
      ).render(model);
      expect(out, contains('@ZorphyValue()'));
      expect(out, contains('abstract class \$NavigationAction {'));
      expect(out, contains('URLRequest get request;'));
      expect(out, isNot(contains('URLRequest_ get')));
    });

    test('static factories re-point identifiers but not strings', () {
      final model = FreezedClassModel(
        name: 'AndroidResource',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableObject,
        staticMethods: [
          '''
  ///Android resource name.
  static AndroidResource_ id({required String name, String? defPackage}) {
    final myAndroidResource_ = 'AndroidResource_';
    return AndroidResource_(name: name, defType: "id");
  }
''',
        ],
      );
      final out = ZorphyRenderer(
        siblingClassNames: const {'AndroidResource'},
      ).render(model);
      expect(out, contains('static AndroidResource id('));
      expect(out, contains('return AndroidResource(name: name'));
      expect(out, contains("myAndroidResource_ = 'AndroidResource_'"));
      expect(out, contains('///Android resource name.'));
    });

    test('expression-bodied static getter and named defaults survive', () {
      final model = FreezedClassModel(
        name: 'Foo',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableObject,
        staticMethods: [
          'static Foo_ get empty => Foo_();',
          'static Foo_ make(int retries) {\n  return Foo_(retries: retries);\n}',
        ],
      );
      final out = ZorphyRenderer(
        siblingClassNames: const {'Foo'},
      ).render(model);
      expect(out, contains('static Foo get empty => Foo();'));
      expect(out, contains('static Foo make(int retries) {'));
    });

    test('enum renders members in order with per-member docs', () {
      final model = FreezedClassModel(
        name: 'NavigationType',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableEnum,
        enumMembers: ['LINK_ACTIVATED', 'FORM_SUBMITTED'],
        enumMemberDocs: ['///Activated.', null],
      );
      final out = ZorphyRenderer().render(model);
      expect(out, contains('enum NavigationType {'));
      expect(out, contains('///Activated.'));
      expect(out, contains('LINK_ACTIVATED'));
      expect(
        out.indexOf('LINK_ACTIVATED') < out.indexOf('FORM_SUBMITTED'),
        isTrue,
      );
    });

    test('enum without docs renders bare', () {
      final model = FreezedClassModel(
        name: 'Svc',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableEnum,
        enumMembers: ['DEFAULT', 'VIDEO'],
      );
      final out = ZorphyRenderer().render(model);
      expect(out, contains('enum Svc { DEFAULT, VIDEO }'));
    });

    test('value object class doc comment is emitted', () {
      final model = FreezedClassModel(
        name: 'GeoPoint',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        docComment: '///A geographic point.',
        dialect: ModelDialect.exchangeableObject,
      );
      final out = ZorphyRenderer().render(model);
      expect(out, contains('///A geographic point.'));
      expect(out, contains('@ZorphyValue()'));
    });

    test('exchangeable field docs and defaults ride the getter', () {
      final model = FreezedClassModel(
        name: 'Permission',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: [
          _f('label', 'String?', required: false, doc: '///Human label.'),
          _f('flags', 'int', required: false, defaultExpression: '7'),
        ],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableObject,
      );
      final out = ZorphyRenderer().render(model);
      expect(out, contains('///Human label.'));
      expect(out, contains('@JsonKey(defaultValue: 7)'));
      expect(out, contains('int get flags;'));
      expect(out, contains('String? get label;'));
      // The no-default getter must NOT gain an annotation: pins the
      // `!= null` polarity (a flipped condition tags `label` instead).
      expect(out, isNot(contains('defaultValue: null')));
      expect(out, contains('@JsonKey(defaultValue: 7)\n  int get flags;'));
    });

    test('enum class doc comment is emitted', () {
      final model = FreezedClassModel(
        name: 'CacheMode',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        docComment: '///How to cache.',
        dialect: ModelDialect.exchangeableEnum,
        enumMembers: ['NONE'],
      );
      final out = ZorphyRenderer().render(model);
      expect(out, contains('///How to cache.'));
      expect(out, contains('enum CacheMode { NONE }'));
    });

    test('static factory signature is reconstructed exactly', () {
      // Pins the full parameter list: required-positional, nullable
      // function-typed (the `?` after Function(...) comes from
      // suffix.question), and required/optional named params — optional
      // and named params travel through the optionalParameters path.
      final model = FreezedClassModel(
        name: 'Codec',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableObject,
        staticMethods: [
          'static Codec_ encode(int Function(String text)? encoder, '
              '{required String tag, String? note}) {\n'
              '  return Codec_(encoder, tag: tag, note: note);\n'
              '}\n',
        ],
      );
      final out = ZorphyRenderer(
        siblingClassNames: const {'Codec'},
      ).render(model);
      expect(
        out,
        contains(
          'static Codec encode(\n'
          '    int Function(String text)? encoder, {\n'
          '    required String tag,\n'
          '    String? note,\n'
          '  }) {',
        ),
      );
    });

    test('legacy callback syntax normalizes to the modern function type', () {
      // `int decode(String text)? cb` parses as a FunctionTyped suffix whose
      // `?` is REQUIRED by that grammar (the parser only builds a suffix after
      // consuming the question token, and error recovery drops the trailing
      // `cb, {String? note}`), so the suffix branch always emits `?` — line
      // 315's ternary was unreachable-dead and was simplified to a literal.
      final model = FreezedClassModel(
        name: 'Decoder',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableObject,
        staticMethods: [
          'static Decoder_ legacy(int decode(String text)? cb, '
              '{String? note}) {\n'
              '  return Decoder_(cb, note: note);\n'
              '}\n',
        ],
      );
      final out = ZorphyRenderer(
        siblingClassNames: const {'Decoder'},
      ).render(model);
      expect(
        out,
        contains('static Decoder legacy(int Function(String text)? decode) {'),
      );
    });

    test('a sole optional-named param is emitted as a named parameter', () {
      // Without any required-named sibling, the braces-vs-brackets choice is
      // driven by this parameter alone: if the isOptionalNamed branch were
      // skipped, the param would travel as positional and no `{}` would
      // appear around `mode` at all.
      final model = FreezedClassModel(
        name: 'Runner',
        filePath: 'lib/in.dart',
        typeParameters: const [],
        fields: const [],
        variants: const [],
        hasFromJson: false,
        hasToJson: false,
        isUnfreezed: false,
        manualItems: const [],
        spanStart: 0,
        spanEnd: 1,
        dialect: ModelDialect.exchangeableObject,
        staticMethods: [
          'static Runner_ run({String? mode}) {\n'
              '  return Runner_(mode: mode);\n'
              '}\n',
        ],
      );
      final out = ZorphyRenderer(
        siblingClassNames: const {'Runner'},
      ).render(model);
      expect(out, contains('static Runner run({String? mode}) {'));
    });
  });
}
