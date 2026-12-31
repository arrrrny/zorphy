// Paired test for zorphy/lib/src/common/classes.dart (§3.9). The descriptor
// classes (Interface / InterfaceWithComment / ClassDef / GenericsNameType /
// MethodDetails) are the parser's IR shapes; their constructors, defaults and
// toString rendering are the behavior. Test data uses empty param/field lists
// where the full element types are unnecessary.

import 'package:test/test.dart';
import 'package:zorphy/src/common/classes.dart';
import 'package:zorphy/src/common/name_type.dart';

void main() {
  group('GenericsNameType', () {
    test('renders name:type and stores both', () {
      final g = GenericsNameType('T', 'num');
      expect(g.name, 'T');
      expect(g.type, 'num');
      expect(g.toString(), 'T:num');
    });

    test('a null type renders as an empty suffix', () {
      expect(GenericsNameType('T', null).toString(), 'T:null');
    });
  });

  group('Interface', () {
    test('constructs from generic lists and renders the name', () {
      final iface = Interface('Iface', ['num'], ['T'], [
        NameType('x', 'String'),
      ]);
      expect(iface.interfaceName, 'Iface');
      expect(iface.typeParams, hasLength(1));
      expect(iface.typeParams.single.name, 'T');
      expect(iface.typeParams.single.type, 'num');
      expect(iface.fields, hasLength(1));
      expect(iface.isExplicitSubType, isFalse);
      expect(iface.isSealed, isFalse);
      expect(iface.hidePublicConstructor, isFalse);
      expect(iface.wireValue, isNull);
      expect(iface.toString(), contains('Iface'));
    });

    test('fromGenerics reuses prebuilt type params and honors flags', () {
      final iface = Interface.fromGenerics(
        'Iface2',
        [NameType('T', 'Object')],
        [NameType('y', 'int')],
        true, // isExplicitSubType
        true, // isSealed
        true, // hidePublicConstructor
        '\$Iface2', // wireValue
      );
      expect(iface.isExplicitSubType, isTrue);
      expect(iface.isSealed, isTrue);
      expect(iface.hidePublicConstructor, isTrue);
      expect(iface.wireValue, '\$Iface2');
    });
  });

  group('InterfaceWithComment', () {
    test('carries the comment and sealed flag', () {
      final iface = InterfaceWithComment(
        'Iface3',
        ['num'],
        ['T'],
        [NameType('z', 'bool')],
        comment: 'a comment',
        isSealed: true,
      );
      expect(iface.comment, 'a comment');
      expect(iface.isSealed, isTrue);
      expect(iface.toString(), contains('Iface3'));
    });
  });

  group('ClassDef', () {
    test('stores the shape and base types', () {
      final def = ClassDef(true, 'Cls', [], [], ['Base', 'mixin.Mix']);
      expect(def.isAbstract, isTrue);
      expect(def.name, 'Cls');
      expect(def.baseTypes, ['Base', 'mixin.Mix']);
      expect(def.generics, isEmpty);
      expect(def.fields, isEmpty);
    });
  });

  group('MethodDetails', () {
    test('stores the signature', () {
      final method = MethodDetails<Object>(
        null,
        'doThing',
        <NameTypeClassCommentData<Object>>[],
        <NameTypeClassCommentData<Object>>[],
        <GenericsNameType>[],
        'void',
      );
      expect(method.methodName, 'doThing');
      expect(method.returnType, 'void');
      expect(method.paramsPositional, isEmpty);
      expect(method.paramsNamed, isEmpty);
      expect(method.generics, isEmpty);
    });
  });
}
