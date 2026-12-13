import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_fields_generator.dart';
import 'package:zorphy/src/emission/intent_emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/emission/mock_fixture_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

String _compact(String source) => source.replaceAll(RegExp(r'\s+'), '');

void main() {
  group('PolymorphicPatchEmitter wireName and ignore (#1025)', () {
    test('uses wireName in toWire, fromWire, changedPaths and omits ignored '
        'fields', () {
      final fields = [
        NameTypeClassComment(
          'internalId',
          'String',
          'Record',
          wireName: 'external_id',
        ),
        NameTypeClassComment('plain', 'String', 'Record'),
        NameTypeClassComment('cache', 'String', 'Record', ignore: true),
      ];
      final emitted = _compact(
        const PolymorphicPatchEmitter().emitStandalone(
          name: 'Record',
          fields: fields,
        ),
      );

      expect(emitted, contains("wire['external_id']="));
      expect(emitted, contains("wire['plain']="));
      expect(emitted, isNot(contains("wire['internalId']")));
      expect(emitted, isNot(contains("wire['cache']")));

      expect(emitted, contains("ops.containsKey('external_id')"));
      expect(emitted, contains("ops['external_id']"));
      expect(emitted, contains(r"'$prefix/external_id'"));
      expect(emitted, isNot(contains("ops.containsKey('internalId')")));
      expect(emitted, isNot(contains("ops.containsKey('cache')")));

      expect(emitted, contains("'/external_id'"));
      expect(emitted, contains(r"'/external_id$pointer'"));
      expect(emitted, contains("'/plain'"));

      // An ignored field is not on the wire: no changed path, and fromWire
      // constructs it unchanged instead of reading an undeclared local.
      expect(emitted, isNot(contains('this.cache.changedPaths')));
      expect(emitted, contains('cache:constPatchValue<String>.unchanged()'));
      expect(emitted, isNot(contains('cacheValue')));
    });

    test('rejects a wireName that collides with a reserved patch key', () {
      expect(
        () => const PolymorphicPatchEmitter().emitStandalone(
          name: 'Bad',
          fields: [
            NameTypeClassComment('label', 'String', 'Bad', wireName: 'ops'),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => const PolymorphicPatchEmitter().emitStandalone(
          name: 'BadLeading',
          fields: [
            NameTypeClassComment(
              'label',
              'String',
              'BadLeading',
              wireName: '_ops',
            ),
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  group('IntentEmitter, JsonPointerEmitter, EntityFieldsGenerator (#1025)', () {
    test('IntentEmitter plumbs wireName and isIgnored into wire codec', () {
      final node = ZorphyNodeIr(
        className: r'$UpdateProfileIntent',
        cleanName: 'UpdateProfileIntent',
        archetype: ArchetypeKind.intent,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'intent',
        discriminatorValue: 'update_profile_intent',
        replaySafe: true,
        isSyntheticLeaf: false,
        fields: const [
          ZorphyFieldIr(name: 'userId', type: 'String', wireName: 'user_id'),
          ZorphyFieldIr(
            name: 'localTrace',
            type: 'String',
            isIgnored: true,
            constructorDefault: "'none'",
          ),
        ],
      );
      final ir = PolymorphicIr(
        nodes: {node.className: node},
        roots: [node],
        diagnostics: const [],
      );
      final emitted = _compact(IntentEmitter().emitIntents(ir));

      expect(emitted, contains("rawMap['user_id']"));
      expect(emitted, contains("'user_id':this.userId"));
      expect(
        emitted,
        contains(
          "ZorphyIntentDigest.compute(intentName,{'user_id':this.userId",
        ),
      );
      expect(emitted, isNot(contains("rawMap['localTrace']")));
      expect(emitted, isNot(contains("'localTrace':this.localTrace")));
    });

    test('JsonPointerEmitter and EntityFieldsGenerator use wireName', () {
      final node = ZorphyNodeIr(
        className: r'$Item',
        cleanName: 'Item',
        archetype: ArchetypeKind.entity,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: 'item',
        replaySafe: null,
        isSyntheticLeaf: false,
        fields: const [
          ZorphyFieldIr(name: 'itemId', type: 'String', wireName: 'item_id'),
          ZorphyFieldIr(name: 'localTrace', type: 'String', isIgnored: true),
        ],
      );
      final ir = PolymorphicIr(
        nodes: {node.className: node},
        roots: [node],
        diagnostics: const [],
      );
      final pointerFields = JsonPointerEmitter(ir).pointerConstFields();
      final pointerText = _compact(
        ZorphyEmitter().emitSpecs(pointerFields[r'$Item']!),
      );
      expect(pointerText, contains("'/item_id'"));

      final fieldsClasses = const EntityFieldsGenerator().fieldsClasses(ir);
      final fieldsText = _compact(ZorphyEmitter().emitSpecs(fieldsClasses));
      expect(fieldsText, contains("jsonKey:'item_id'"));
      expect(fieldsText, contains("wireName:'item_id'"));
      expect(fieldsText, contains('ignore:true'));
      expect(fieldsText, contains('pointer:Item.itemIdPointer'));
    });

    test(
      'MockFixtureEmitter seeds List<Enum> and Map<String, Enum> by index',
      () {
        final node = ZorphyNodeIr(
          className: r'$TagSet',
          cleanName: 'TagSet',
          archetype: ArchetypeKind.value,
          isSealedRoot: true,
          isAbstractIntermediate: false,
          isConcreteLeaf: true,
          superTypes: const [],
          directSubTypes: const [],
          allConcreteLeaves: const [],
          discriminatorKey: 'kind',
          discriminatorValue: 'tag_set',
          replaySafe: null,
          isSyntheticLeaf: false,
          fields: const [
            ZorphyFieldIr(
              name: 'roles',
              type: 'List<Role>',
              enumElementTypes: {'Role'},
            ),
            ZorphyFieldIr(
              name: 'byName',
              type: 'Map<String, Role>',
              enumElementTypes: {'Role'},
            ),
          ],
        );
        final emitted = _compact(MockFixtureEmitter().emitForNode(node));
        expect(emitted, contains('Role.values['));
        expect(emitted, contains('%Role.values.length]'));
      },
    );
  });
}
