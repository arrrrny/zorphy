// Mirrored pair for `lib/src/emission/entity_descriptor_generator.dart`
// (AGENTS.md rule 9): the generated `decodeKey` body must not let a
// principal-key component shadow its own locals.
//
// Review finding on arrrrny/zorphy#1006: naming each local after its
// component emits `final key = key['key'];` (`referenced_before_declaration`)
// and a component named `violations` collides with the violations list
// (`duplicate_definition`) — a descriptor that does not compile. The locals
// are index-based instead, while the JSON pointer and the record labels keep
// the real field name.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_descriptor_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {bool isNullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: isNullable);

ZorphyNodeIr _node(
  String className, {
  required List<ZorphyFieldIr> fields,
  List<String> principalKeyFields = const ['id'],
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool isConcreteLeaf = true,
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: isConcreteLeaf,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: principalKeyFields,
  fields: fields,
);

String _render(
  ZorphyNodeIr node, {
  Map<String, Map<String, String>> pointerConstNames = const {},
}) => ZorphyEmitter().emitSpecs(
  EntityDescriptorGenerator(
    PolymorphicIr(
      nodes: {node.qualifiedName: node},
      roots: [node],
      diagnostics: const [],
    ),
    pointerConstNames: pointerConstNames,
  ).descriptorClasses(),
);

String _renderNodes(List<ZorphyNodeIr> nodes) => ZorphyEmitter().emitSpecs(
  EntityDescriptorGenerator(
    PolymorphicIr(
      nodes: {for (final node in nodes) node.qualifiedName: node},
      roots: [nodes.first],
      diagnostics: const [],
    ),
  ).descriptorClasses(),
);

void main() {
  group('EntityDescriptorGenerator.decodeKey local naming', () {
    test('a component named key or violations never shadows a local', () {
      final code = _render(
        _node(
          r'$Listing',
          principalKeyFields: ['key', 'violations'],
          fields: [_fld('key', 'String'), _fld('violations', 'int')],
        ),
      );

      expect(code, contains("final c0 = key['key'];"));
      expect(code, contains("final c1 = key['violations'];"));
      // The pointer still names the component, not the local.
      expect(code, contains("path: '/key'"));
      expect(code, contains("path: '/violations'"));
      expect(
        code,
        contains(
          'return BoundaryOk((key: c0 as String, violations: c1 as int));',
        ),
      );
      // The collisions the old component-named locals produced must be gone
      // (`final key = key['key'];`, `final violations = key['violations'];`).
      expect(code, isNot(contains("final key = key['key'];")));
      expect(code, isNot(contains("final violations = key['violations'];")));
    });

    test('a key violation reads the declared pointer constant (#802, #803)', () {
      // The entity class declares `static const String <field>Pointer`, and the
      // descriptor is a SIBLING declaration, so a violation that re-emitted
      // `'/id'` would leave the composed library with two literals for one
      // field (the #803 finding `test/runtime/json_pointer_emitter_test.dart`
      // pins). Given the allocation, the descriptor references the constant —
      // qualified, because it lives on the entity — and the `const
      // FieldViolation(…)` `validateKey` emits stays a const expression.
      final node = _node(
        r'$Product',
        principalKeyFields: ['id', 'sku'],
        fields: [_fld('id', 'String'), _fld('sku', 'String')],
      );
      final code = _render(
        node,
        pointerConstNames: {
          node.className: const {'id': 'idPointer', 'sku': 'skuPointer'},
        },
      );

      expect(code, contains('path: Product.idPointer,'));
      expect(code, contains('path: Product.skuPointer,'));
      expect(code, isNot(contains("path: '/id'")));
      expect(code, isNot(contains("path: '/sku'")));
    });

    test('without an allocation the literal stays (direct-emitter callers)', () {
      // The allocation is an optional input: an emitter driven directly — the
      // golden suites build specs without one — must keep emitting the literal
      // rather than an undeclared `<Entity>.<field>Pointer` name.
      final code = _render(
        _node(
          r'$Product',
          principalKeyFields: ['id', 'sku'],
          fields: [_fld('id', 'String'), _fld('sku', 'String')],
        ),
      );

      expect(code, contains("path: '/id'"));
      expect(code, contains("path: '/sku'"));
      expect(code, isNot(contains('Product.idPointer')));
    });

    test('a scalar identity answers its single local', () {
      final code = _render(
        _node(
          r'$Product',
          principalKeyFields: ['id'],
          fields: [_fld('id', 'String')],
        ),
      );

      expect(code, contains("final c0 = key['id'];"));
      expect(code, contains('return BoundaryOk(c0 as String);'));
    });

    test('a value node is described without a key local or key method', () {
      // arrrrny/zorphy#1167: values share the descriptor surface but carry no
      // identity, so none of the principal-key machinery may be emitted for
      // one.
      final code = _render(
        _node(
          r'$UpdateAddressInput',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('street', 'String')],
        ),
      );

      expect(code, contains('ZorphyValueDescriptor<UpdateAddressInput>'));
      expect(code, contains('return entity.toWire();'));
      expect(code, isNot(contains("key['")));
      expect(code, isNot(contains('principalKeyFields')));
    });
  });

  group('EntityDescriptorGenerator capability implements (#1274)', () {
    // The emitter wraps the implements clause; read a whitespace-collapsed
    // view so the assertion pins the SET and ORDER, not the formatting.
    String flat(String code) => code.replaceAll(RegExp(r'\s+'), ' ');

    test('a single-key entity descriptor declares the wire and digest capabilities', () {
      final code = flat(
        _render(
          _node(
            r'$Product',
            principalKeyFields: ['id'],
            fields: [_fld('id', 'String')],
          ),
        ),
      );

      expect(
        code,
        contains(
          'implements ZorphySingleKeyDescriptor<Product>, '
          'ZorphyPatchWireDecodable<Product>, '
          'ZorphyKeyMapDigestible<Product>, '
          'ZorphySingleKeyDigestible<Product>',
        ),
      );
    });

    test('a composite-key entity descriptor declares the composite digest capability', () {
      final code = flat(
        _render(
          _node(
            r'$Listing',
            principalKeyFields: ['sellerId', 'sku'],
            fields: [_fld('sellerId', 'String'), _fld('sku', 'String?')],
          ),
        ),
      );

      expect(
        code,
        contains(
          'implements ZorphyCompositeKeyDescriptor<Listing, ListingKey>, '
          'ZorphyPatchWireDecodable<Listing>, '
          'ZorphyKeyMapDigestible<Listing>, '
          'ZorphyCompositeKeyDigestible<Listing, ListingKey>',
        ),
      );
    });

    test('a value descriptor declares no entity capability', () {
      final code = _render(
        _node(
          r'$UpdateAddressInput',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('street', 'String')],
        ),
      );

      expect(code, isNot(contains('ZorphyPatchWireDecodable')));
      expect(code, isNot(contains('ZorphyKeyMapDigestible')));
      expect(code, isNot(contains('Digestible')));
    });
  });

  group('EntityDescriptorGenerator nested fieldByPath chains', () {
    // Formatting-agnostic view of the generated source.
    String compact(String code) => code.replaceAll(RegExp(r'\s+'), '');

    test('a multi-level nullable chain guards and null-asserts every hop', () {
      final leaf = _node(
        r'$Leaf',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
        fields: [_fld('id', 'String')],
      );
      final mid = _node(
        r'$Mid',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
        fields: [_fld('leaf', r'$Leaf', isNullable: true)],
      );
      final root = _node(
        r'$Root',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
        fields: [_fld('mid', r'$Mid', isNullable: true)],
      );
      final code = compact(_renderNodes([root, mid, leaf]));

      expect(
        code,
        contains(
          '(entity)=>entity.mid!=null&&entity.mid!.leaf!=null'
          '?entity.mid!.leaf!.id:null',
        ),
      );
      expect(
        code,
        contains('entity.mid!=null&&entity.mid!.leaf!=null?entity.copyWith('),
      );
      expect(code, contains('mid:entity.mid!.copyWith('));
      expect(
        code,
        contains('leaf:entity.mid!.leaf!.copyWith(id:valueasString)'),
      );
      // The broken cumulative-chain emission repeated the prefix.
      expect(code, isNot(contains('entity.mid!.entity')));
    });

    test('a nested leaf under a sealed union root is not expanded', () {
      final unionRoot = _node(
        r'$$Shape',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
        isConcreteLeaf: false,
        fields: [_fld('id', 'String', isNullable: true)],
      );
      final card = _node(
        r'$Card',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
        fields: [_fld('title', 'String', isNullable: true)],
      );
      final holder = _node(
        r'$Holder',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
        fields: [_fld('shape', r'$$Shape', isNullable: true)],
      );
      final code = compact(_renderNodes([holder, unionRoot, card]));

      expect(code, contains("_descriptorPointers=['/shape']"));
      expect(code, isNot(contains('/shape/id')));
      // A union root carries no `copyWith`; emitting one does not compile.
      expect(code, isNot(contains('entity.shape!.copyWith')));
    });

    // Issue #1763: `_nestedChainSet` emitted `value as $leafType`
    // unconditionally, so a nested leaf typed `Object?` got the redundant
    // `value as Object?` that `dart analyze --fatal-infos` rejects as
    // unnecessary_cast on the generated part. The fix routes it through
    // `helpers.narrowingCast`, which drops the cast only for the nullable top
    // type and keeps it for `Object` and ordinary narrowing types.
    group('nested Object? leaf cast (#1763)', () {
      String compact(String code) => code.replaceAll(RegExp(r'\s+'), '');

      test('a nested Object? leaf omits the redundant cast', () {
        final parent = _node(
          r'$Parent',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('customFields', 'Object', isNullable: true)],
        );
        final root = _node(
          r'$Root',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('parent', r'$Parent')],
        );
        final code = compact(_renderNodes([root, parent]));

        // The nested leaf is reachable and bridged through /parent/customFields.
        expect(code, contains('/parent/customFields'));
        // ...but the write bridge must not widen `value` to the nullable top
        // type: that cast cannot narrow and is the unnecessary_cast the issue
        // reports on the generated part.
        expect(code, isNot(contains('valueasObject?')));
        // The complete nested write bridge, asserted as a whole so a wrong cast
        // in the nested position cannot slip through a partial match
        // (CodeRabbit review 2027-01-02): the Object? leaf bridges bare, with
        // no cast anywhere in the complete expression.
        expect(code, contains('entity.parent.copyWith(customFields:value)'));
        expect(
          code,
          isNot(contains('entity.parent.copyWith(customFields:valueas')),
        );
      });

      test('a nested non-nullable Object leaf retains its cast', () {
        final parent = _node(
          r'$Parent',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('customFields', 'Object', isNullable: false)],
        );
        final root = _node(
          r'$Root',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('parent', r'$Parent')],
        );
        final code = compact(_renderNodes([root, parent]));

        // narrowingCast keeps the cast for the non-nullable top type `Object`
        // (it only drops the nullable `Object?`), so the write still narrows.
        expect(code, contains('valueasObject'));
        expect(code, isNot(contains('valueasObject?')));
        // Complete nested write bridge with the cast retained, asserted as a
        // whole (CodeRabbit review 2027-01-02): pins the required nested Object
        // cast so a site that drops it (e.g. promotedCast) fails here.
        expect(
          code,
          contains('entity.parent.copyWith(customFields:valueasObject)'),
        );
      });

      test('a nested String leaf retains its narrowing cast', () {
        final parent = _node(
          r'$Parent',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('customFields', 'String')],
        );
        final root = _node(
          r'$Root',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('parent', r'$Parent')],
        );
        final code = compact(_renderNodes([root, parent]));

        // An ordinary narrowing type still casts — the fix must not over-apply.
        expect(code, contains('valueasString'));
        // Complete nested write bridge with the String cast retained, asserted
        // as a whole (CodeRabbit review 2027-01-02).
        expect(
          code,
          contains('entity.parent.copyWith(customFields:valueasString)'),
        );
      });
    });
  });

  group('descriptor field name survives a hide-Field barrel (#1667)', () {
    test('emits ZorphyDescriptorField, never the bare hidden Field', () {
      final code = _render(
        _node(
          r'$Product',
          fields: [_fld('id', 'String'), _fld('name', 'String')],
        ),
      );
      // The owning library may import only `package:zuraffa_core/zuraffa_core.dart`,
      // whose barrel re-exports zorphy_annotation with `hide Field` (issue
      // #2618, avoiding a code_builder.Field collision). A generated part is
      // directive-free, so it can only name symbols its owner imports — and
      // `Field` is not among them, which is the issue #1667 compile error. The
      // emitter must therefore emit the transparent alias instead: the same
      // type, but a name the `hide` does not touch.
      expect(code, contains('ZorphyDescriptorField<'));
      // After removing the qualified names, any remaining bare `Field<` /
      // `Field(` is the hidden legacy name the emitter must not spell.
      final stripped = code
          .replaceAll('ZorphyDescriptorField', '')
          .replaceAll('ZorphyField', '');
      expect(stripped, isNot(contains('Field<')));
      expect(stripped, isNot(contains('Field(')));
    });
  });

  group(
    'EntityDescriptorGenerator sibling reuse and cycle guards (G3/TDD1)',
    () {
      test('emits nested fieldByPath pointers for sibling fields of the same nested type', () {
        final address = _node(
          r'$Address',
          archetype: ArchetypeKind.value,
          principalKeyFields: const [],
          fields: [_fld('city', 'String')],
        );
        final order = _node(
          r'$Order',
          archetype: ArchetypeKind.entity,
          principalKeyFields: const ['id'],
          fields: [
            _fld('id', 'String'),
            _fld('billingAddress', r'$Address'),
            _fld('shippingAddress', r'$Address'),
          ],
        );
        final code = _renderNodes([order, address]);
        expect(code, contains("'/billingAddress/city'"));
        expect(code, contains("'/shippingAddress/city'"));
      });

      test(
        'terminates on self-referential nested entity without stack overflow',
        () {
          final node = _node(
            r'$Node',
            archetype: ArchetypeKind.entity,
            principalKeyFields: const ['id'],
            fields: [
              _fld('id', 'String'),
              _fld('label', 'String'),
              _fld('next', r'$Node', isNullable: true),
            ],
          );
          final code = _renderNodes([node]);
          expect(code, contains("'/label'"));
        },
      );
    },
  );
}
