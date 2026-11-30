import 'package:test/test.dart';
import 'package:zorphy/src/common/classes.dart';
import 'package:zorphy/src/common/name_type.dart';

void main() {
  test('Interface normalizes generic names and bounds and preserves flags', () {
    final fields = [NameType('id', 'String')];
    final interface = Interface(
      'Product',
      ['Object?', null],
      ['T', 'U'],
      fields,
      true,
      true,
      true,
      'product-v1',
    );

    expect(interface.interfaceName, 'Product');
    expect(interface.typeParams.map((type) => type.name), ['T', 'U']);
    expect(interface.typeParams.map((type) => type.type), ['Object?', '']);
    expect(interface.fields, same(fields));
    expect(interface.isExplicitSubType, isTrue);
    expect(interface.isSealed, isTrue);
    expect(interface.hidePublicConstructor, isTrue);
    expect(interface.wireValue, 'product-v1');
    expect(interface.toString(), 'Product|[T: Object?, U: ]|[id: String]');
  });

  test('Interface rejects mismatched generic name and bound lists', () {
    expect(
      () => Interface('Product', ['Object?'], [], []),
      throwsA(isA<AssertionError>()),
    );
  });

  test('Interface.fromGenerics preserves prebuilt values and defaults', () {
    final typeParams = [NameType('T', 'Object?')];
    final fields = [NameType('id', 'String')];
    final interface = Interface.fromGenerics('Product', typeParams, fields);

    expect(interface.typeParams, same(typeParams));
    expect(interface.fields, same(fields));
    expect(interface.isExplicitSubType, isFalse);
    expect(interface.isSealed, isFalse);
    expect(interface.hidePublicConstructor, isFalse);
    expect(interface.wireValue, isNull);
  });

  test(
    'InterfaceWithComment normalizes null generics and preserves metadata',
    () {
      final fields = [NameType('id', 'String')];
      final interface = InterfaceWithComment(
        'Product',
        [null],
        ['T'],
        fields,
        comment: 'A product',
        isSealed: true,
        hidePublicConstructor: true,
      );

      expect(interface.interfaceName, 'Product');
      expect(interface.typeParams.single.name, 'T');
      expect(interface.typeParams.single.type, '');
      expect(interface.fields, same(fields));
      expect(interface.comment, 'A product');
      expect(interface.isExplicitSubType, isFalse);
      expect(interface.isSealed, isTrue);
      expect(interface.hidePublicConstructor, isTrue);
      expect(interface.toString(), 'Product|[T: ]|[id: String]');
    },
  );

  test('ClassDef and GenericsNameType preserve descriptor values', () {
    final fields = [NameTypeClassComment('id', 'String', null)];
    final generics = [GenericsNameType('T', 'Object?')];
    final baseTypes = ['Base'];
    final definition = ClassDef(true, 'Product', fields, generics, baseTypes);

    expect(definition.isAbstract, isTrue);
    expect(definition.name, 'Product');
    expect(definition.fields, same(fields));
    expect(definition.generics, same(generics));
    expect(definition.baseTypes, same(baseTypes));
    expect(generics.single.toString(), 'T:Object?');
    expect(GenericsNameType('T', null).toString(), 'T:null');
  });

  test(
    'MethodDetails preserves comments, parameters, generics, and return type',
    () {
      final positional = [
        NameTypeClassCommentData<int>('id', 'String', null, meta1: 1),
      ];
      final named = [
        NameTypeClassCommentData<int>('flag', 'bool', null, meta1: 2),
      ];
      final generics = [GenericsNameType('T', 'Object?')];
      final method = MethodDetails<int>(
        'A method',
        'run',
        positional,
        named,
        generics,
        'Future<void>',
      );

      expect(method.methodComment, 'A method');
      expect(method.methodName, 'run');
      expect(method.paramsPositional, same(positional));
      expect(method.paramsNamed, same(named));
      expect(method.generics, same(generics));
      expect(method.returnType, 'Future<void>');
    },
  );
}
