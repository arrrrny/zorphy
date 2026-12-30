// Paired test for zorphy/lib/src/emission/json_pointer_resolution.dart: the
// rebuild/switch closures and the subtype read/write dispatch relocated into
// this part under #1581. These mirror the fallbacks/wildcard cases in
// json_pointer_emitter_test.dart, now asserted against the relocated builders.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _node(
  String className, {
  String lib = 'test.dart',
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
}) =>
    ZorphyNodeIr(
      className: className,
      qualifiedName: '$lib#$className',
      cleanName: concreteTypeName(className),
      archetype: ArchetypeKind.entity,
      isSealedRoot: !concreteLeaf,
      isAbstractIntermediate: !concreteLeaf,
      isConcreteLeaf: concreteLeaf,
      superTypes: const [],
      directSubTypes: directSubTypes,
      allConcreteLeaves: allConcreteLeaves,
      discriminatorKey: 'discriminator',
      discriminatorValue: concreteTypeName(className).toLowerCase(),
      principalKeyFields: const ['id'],
      fields: fields,
      typeParameters: typeParameters,
    );

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
      nodes: {for (final n in nodes) n.qualifiedName: n},
      roots: nodes,
      diagnostics: const [],
    );

String _render(PolymorphicIr ir) => ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = '_Probe';
        c.methods.addAll(JsonPointerEmitter(ir).resolvePathMethods().values);
      }),
    ]);

String _renderWithLocal(
  PolymorphicIr ir,
  Set<String> localQualNames,
) =>
    ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = '_Probe';
        c.methods.addAll(
          JsonPointerEmitter(ir, localQualNames: localQualNames)
              .resolvePathMethods()
              .values,
        );
      }),
    ]);

void main() {
  test('a pruned generic leaf keeps the subtype read/write fallbacks', () {
    final inner = _node(r'$Inner', fields: [_fld('id', 'String')]);
    final generic = _node(r'$Gen', typeParameters: ['T']);
    final root = _node(
      r'$Hub',
      concreteLeaf: false,
      directSubTypes: [inner, generic],
    );

    final code = _render(_ir([root]));

    expect(code, contains('Inner _node => _node.id'));
    expect(code, contains('_ => null'));
    expect(
      code,
      contains('Inner _node => _node.copyWith(id: value as String)'),
    );
    expect(code, contains('_ => root'));
  });

  test('a fully covered generic-free hierarchy omits the fallbacks', () {
    final click = _node(r'$Click', fields: [_fld('id', 'String')]);
    final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
    final root = _node(
      r'$UiEvent',
      concreteLeaf: false,
      directSubTypes: [click, hover],
      allConcreteLeaves: [click, hover],
      fields: [_fld('id', 'String')],
    );

    final code = _render(_ir([root]));

    expect(
      code,
      contains('Click _node => _node.copyWith(id: value as String)'),
    );
    expect(
      code,
      contains('Hover _node => _node.copyWith(id: value as String)'),
    );
    expect(code, isNot(contains('_ => root')));
  });

  test('a foreign receiver still throws (locality gap retained, #1391)', () {
    final local = _node(
      r'$Local',
      lib: 'a.dart',
      fields: [_fld('id', 'String')],
    );
    final foreign = _node(
      r'$Foreign',
      lib: 'b.dart',
      fields: [_fld('id', 'String')],
    );
    final root = _node(
      r'$Root',
      concreteLeaf: false,
      directSubTypes: [local, foreign],
      allConcreteLeaves: [local, foreign],
      fields: [_fld('id', 'String')],
    );
    final code = _renderWithLocal(_ir([root]), {
      root.qualifiedName,
      local.qualifiedName,
    });
    expect(code, contains('cannot rebuild a receiver this part cannot name'));
  });

  test('a fully local hierarchy with localQualNames stays exhaustive', () {
    final click = _node(r'$Click', fields: [_fld('id', 'String')]);
    final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
    final root = _node(
      r'$UiEvent',
      concreteLeaf: false,
      directSubTypes: [click, hover],
      allConcreteLeaves: [click, hover],
      fields: [_fld('id', 'String')],
    );

    final code = _renderWithLocal(_ir([root]), {
      click.qualifiedName,
      hover.qualifiedName,
    });

    expect(code, isNot(contains('_ => root')));
    expect(code, isNot(contains('_ => throw')));
  });
}