// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_named_constructors.dart:
// redirect mirroring and the constructor-signature compatibility it decides on.

import 'package:logging/logging.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _value(String className, List<ZorphyNamedConstructorIr> ctors) =>
    ZorphyNodeIr(
      className: className,
      cleanName: concreteTypeName(className),
      archetype: ArchetypeKind.value,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: concreteTypeName(className).toLowerCase(),
      principalKeyFields: const ['id'],
      namedConstructors: ctors,
    );

ZorphyUserParamIr _param(
  String name,
  String? type, {
  bool named = true,
  bool required = true,
  bool fieldFormal = false,
  bool optionalPositional = false,
}) => ZorphyUserParamIr(
  name: name,
  type: type,
  isNamed: named,
  isRequired: required,
  isOptionalPositional: optionalPositional,
  defaultValue: null,
  isFieldFormal: fieldFormal,
);

ZorphyUserParamIr _pos(String name, String? type, {bool optional = false}) =>
    _param(
      name,
      type,
      named: false,
      required: !optional,
      optionalPositional: optional,
    );

ZorphyNamedConstructorIr _generative(
  String name,
  List<ZorphyUserParamIr> parameters, {
  bool isConst = false,
  List<String> initializers = const [],
}) => ZorphyNamedConstructorIr(
  name: name,
  isFactory: false,
  isConst: isConst,
  parameters: parameters,
  initializers: initializers,
  redirectTarget: null,
  documentation: const [],
);

ZorphyNamedConstructorIr _redirect(
  String name,
  List<ZorphyUserParamIr> parameters,
  String target, {
  bool isConst = false,
}) => ZorphyNamedConstructorIr(
  name: name,
  isFactory: true,
  isConst: isConst,
  parameters: parameters,
  initializers: const [],
  redirectTarget: target,
  documentation: const [],
);

String _emit(ZorphyNodeIr node, List<PolymorphicField> fields) =>
    const PolymorphicClassEmitter().emitNode(node: node, fields: fields);

void main() {
  test('a redirect whose signature the target accepts is emitted', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect('alias', [_param('id', 'String')], r'$Config.fromTrusted'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(
      code,
      contains(
        'factory Config.alias({required String id}) = Config.fromTrusted;',
      ),
    );
  });

  test('a const redirect to a non-const target is skipped', () {
    // A collection field makes `fromTrusted` snapshot and therefore non-const;
    // a const alias may not redirect to it.
    final code = _emit(
      _value(r'$Config', [
        _redirect(
          'alias',
          [_param('tags', 'List<String>')],
          r'$Config.fromTrusted',
          isConst: true,
        ),
      ]),
      const [PolymorphicField(name: 'tags', type: 'List<String>')],
    );

    expect(code, isNot(contains('Config.alias(')));
  });

  test(
    'a skipped named constructor is reported on the emission logger',
    () async {
      final records = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(subscription.cancel);

      _emit(
        _value(r'$Config', [
          _redirect(
            'alias',
            [_param('tags', 'List<String>')],
            r'$Config.fromTrusted',
            isConst: true,
          ),
        ]),
        const [PolymorphicField(name: 'tags', type: 'List<String>')],
      );
      await pumpEventQueue();

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.WARNING);
      expect(record.loggerName, 'zorphy.emission');
      expect(
        record.message,
        'zorphy: value Config — skipped named constructor "alias": '
        'its parameter list is not compatible with its redirect target',
      );
    },
  );

  test(
    'a redirect forwarding a named argument the target lacks is skipped',
    () {
      final code = _emit(
        _value(r'$Config', [
          _redirect('alias', [
            _param('other', 'String'),
          ], r'$Config.fromTrusted'),
        ]),
        const [PolymorphicField(name: 'id', type: 'String')],
      );

      expect(code, isNot(contains('Config.alias(')));
    },
  );

  // #1177: the collection field-formal warning needs BOTH halves of its
  // condition. Each case below makes exactly one half true.

  test('a collection field formal carries the collection warning', () {
    final code = _emit(
      _value(r'$Config', [
        _generative('alias', [
          _param('tags', 'List<String>', fieldFormal: true),
        ]),
      ]),
      const [PolymorphicField(name: 'tags', type: 'List<String>')],
    );

    expect(code, contains('The collection parameters are FIELD FORMALS'));
  });

  test('a non-collection field formal carries no collection warning', () {
    final code = _emit(
      _value(r'$Config', [
        _generative('alias', [_param('id', 'String', fieldFormal: true)]),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, isNot(contains('FIELD FORMALS')));
  });

  test('a plain collection parameter carries no collection warning', () {
    final code = _emit(
      _value(r'$Config', [
        _generative(
          'alias',
          [_param('tags', 'List<String>')],
          initializers: const ['tags = const []'],
        ),
      ]),
      const [PolymorphicField(name: 'tags', type: 'List<String>')],
    );

    expect(code, isNot(contains('FIELD FORMALS')));
  });

  // #1177: positionalCount is required + optional, and positionalAt indexes
  // the optional list PAST the required one.

  test('positionalCount counts required and optional positionals', () {
    final code = _emit(
      _value(r'$Config', [
        _generative('base', [
          _pos('x', 'int'),
          _pos('y', 'int'),
          _pos('z', 'int'),
          _pos('w', 'int', optional: true),
          _param('id', 'String', fieldFormal: true, required: false),
        ]),
        _redirect('alias', [
          _pos('a', 'int'),
          _pos('b', 'int'),
          _pos('c', 'int'),
          _pos('d', 'int'),
        ], r'$Config.base'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, contains('Config.alias('));
  });

  test('positionalAt offsets optional positionals by the required count', () {
    final code = _emit(
      _value(r'$Config', [
        _generative('base', [
          _pos('x', 'int'),
          _pos('z0', 'int', optional: true),
          _pos('z1', 'int', optional: true),
          _pos('z2', 'int', optional: true),
          _pos('z3', 'String', optional: true),
          _pos('z4', 'int', optional: true),
          _param('id', 'String', fieldFormal: true, required: false),
        ]),
        _redirect('alias', [
          _pos('a', 'int'),
          _pos('b', 'int', optional: true),
          _pos('c', 'int', optional: true),
          _pos('d', 'int', optional: true),
        ], r'$Config.base'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, contains('Config.alias('));
  });

  test('a const redirect to a const target is emitted', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect(
          'alias',
          [_param('id', 'String')],
          r'$Config.fromTrusted',
          isConst: true,
        ),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, contains('Config.alias('));
  });

  test('a redirect forwarding an argument of the wrong type is skipped', () {
    final code = _emit(
      _value(r'$Config', [
        _generative('base', [
          _pos('x', 'String'),
          _param('id', 'String', fieldFormal: true, required: false),
        ]),
        _redirect('alias', [_pos('a', 'int')], r'$Config.base'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, isNot(contains('Config.alias(')));
  });

  test('a redirect forwarding a wrongly typed named argument is skipped', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect('alias', [_param('id', 'int')], r'$Config.fromTrusted'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, isNot(contains('Config.alias(')));
  });

  // #1177: a null type is dynamic, on either side of the assignability check.

  test('an untyped argument is assignable to a typed target parameter', () {
    final code = _emit(
      _value(r'$Config', [
        _generative('base', [
          _pos('x', 'int'),
          _param('id', 'String', fieldFormal: true, required: false),
        ]),
        _redirect('alias', [_pos('a', null)], r'$Config.base'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, contains('Config.alias('));
  });

  test('a typed argument is assignable to an untyped target parameter', () {
    final code = _emit(
      _value(r'$Config', [
        _generative('base', [
          _pos('x', null),
          _param('id', 'String', fieldFormal: true, required: false),
        ]),
        _redirect('alias', [_pos('a', 'int')], r'$Config.base'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, contains('Config.alias('));
  });

  // Review findings on #1524: top types, Null, generic parsing and generic
  // argument comparison.

  test('Object accepts a non-nullable source', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect('alias', [_param('value', 'String')], r'$Config.fromTrusted'),
      ]),
      const [PolymorphicField(name: 'value', type: 'Object')],
    );

    expect(code, contains('Config.alias('));
  });

  test('a nullable source is not assignable to non-nullable Object', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect('alias', [
          _param('value', 'String?'),
        ], r'$Config.fromTrusted'),
      ]),
      const [PolymorphicField(name: 'value', type: 'Object')],
    );

    expect(code, isNot(contains('Config.alias(')));
  });

  test('Null is not an unconditional top target', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect('alias', [_param('value', 'int')], r'$Config.fromTrusted'),
      ]),
      const [PolymorphicField(name: 'value', type: 'Null')],
    );

    expect(code, isNot(contains('Config.alias(')));
  });

  test('Object? and dynamic still accept any source', () {
    for (final target in ['Object?', 'dynamic']) {
      final code = _emit(
        _value(r'$Config', [
          _redirect('alias', [
            _param('value', 'String?'),
          ], r'$Config.fromTrusted'),
        ]),
        [PolymorphicField(name: 'value', type: target)],
      );

      expect(code, contains('Config.alias('), reason: 'target $target');
    }
  });

  test(
    'covariant generic types recurse: List<int> -> List<num> is accepted',
    () {
      final code = _emit(
        _value(r'$Config', [
          _redirect('alias', [
            _param('items', 'List<int>'),
          ], r'$Config.fromTrusted'),
        ]),
        const [PolymorphicField(name: 'items', type: 'List<num>')],
      );

      expect(code, contains('Config.alias('));
    },
  );

  test(
    'incompatible generic arguments are rejected: List<String> -> List<int>',
    () {
      final code = _emit(
        _value(r'$Config', [
          _redirect('alias', [
            _param('items', 'List<String>'),
          ], r'$Config.fromTrusted'),
        ]),
        const [PolymorphicField(name: 'items', type: 'List<int>')],
      );

      expect(code, isNot(contains('Config.alias(')));
    },
  );

  test('a trailing function suffix after the generic is rejected', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect('alias', [
          _param('fn', 'List<int> Function(String)?'),
        ], r'$Config.fromTrusted'),
      ]),
      const [PolymorphicField(name: 'fn', type: 'List<num> Function(int)?')],
    );

    expect(code, isNot(contains('Config.alias(')));
  });
}
