// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_value_members.dart:
// the copyWith carrier's argument expressions.
//
// Review follow-ups on #1388 (pool task 781a1ee5): (a) a field whose type
// references ANY type parameter — bare (`T? staleData`), bounded (`T extends
// num`), or inside a compound type (`List<T>?`, `Map<String, T>?`) — must keep
// the strict interface parameter; widening it reopens the runtime-cast hole
// #432 fixed. (b) a cross-library child that redeclares a widened parent field
// non-nullable must widen the inherited interface parameter to `Object?` (no
// default) so its `implements` override stays contravariant with the parent's
// `Object? = _sentinel`.

import 'package:logging/logging.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({List<ZorphyFieldIr> fields = const []}) => ZorphyNodeIr(
  className: r'$Widget',
  qualifiedName: r'package:fixture/fixture.dart#$Widget',
  cleanName: concreteTypeName(r'$Widget'),
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'widget',
  principalKeyFields: const ['id'],
  fields: fields,
  typeParameters: const [],
  computedGetters: const [],
);

String _emit(List<PolymorphicField> fields) =>
    const PolymorphicClassEmitter().emit(
      root: _node(),
      fields: {r'$Widget': fields},
      includeSentinelDeclarations: false,
    );

/// A sealed union ROOT, the only node shape that forwards variant factories
/// and user members (and therefore logs the skipped ones).
ZorphyNodeIr _union({
  List<ZorphyVariantFactoryIr> variantFactories = const [],
  List<ZorphyUserMemberIr> userMembers = const [],
}) => ZorphyNodeIr(
  className: r'$Widget',
  qualifiedName: r'package:fixture/fixture.dart#$Widget',
  cleanName: concreteTypeName(r'$Widget'),
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: false,
  isUnion: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'widget',
  principalKeyFields: const [],
  variantFactories: variantFactories,
  userMembers: userMembers,
  typeParameters: const [],
  computedGetters: const [],
);

String _emitUnion({
  List<ZorphyVariantFactoryIr> variantFactories = const [],
  List<ZorphyUserMemberIr> userMembers = const [],
}) => const PolymorphicClassEmitter().emit(
  root: _union(variantFactories: variantFactories, userMembers: userMembers),
  fields: const {
    r'$Widget': [PolymorphicField(name: 'id', type: 'String')],
  },
  includeSentinelDeclarations: false,
);

/// Extracts the body of `abstract interface class <className>` from [emitted]
/// (including its `implements` clause and type parameters) so an assertion can
/// target the INTERFACE signature specifically, not the carrier that widens the
/// same parameters to `Object? = _sentinel`.
String _interfaceBlockOf(String emitted, String className) {
  final start = emitted.indexOf('abstract interface class $className');
  expect(start, isNot(-1), reason: 'no $className interface in emitted code');
  final brace = emitted.indexOf('{', start);
  var depth = 0;
  var i = brace;
  for (; i < emitted.length; i++) {
    if (emitted[i] == '{') depth++;
    if (emitted[i] == '}') {
      depth--;
      if (depth == 0) break;
    }
  }
  return emitted.substring(start, i + 1);
}

/// A generic leaf node with [typeParameters] (raw declarations, bounds
/// included, e.g. `T extends num`) and [fields], emitted as a standalone
/// fragment — the shape the #1387 classifier reads.
String _genericEmit(
  List<String> typeParameters,
  List<PolymorphicField> fields,
) {
  final node = ZorphyNodeIr(
    className: r'$Widget',
    qualifiedName: r'package:fixture/fixture.dart#$Widget',
    cleanName: 'Widget',
    archetype: ArchetypeKind.entity,
    isSealedRoot: true,
    isAbstractIntermediate: false,
    isConcreteLeaf: true,
    superTypes: const [],
    directSubTypes: const [],
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: 'widget',
    principalKeyFields: const ['id'],
    fields: const <ZorphyFieldIr>[], // effective fields ride the emit map
    typeParameters: typeParameters,
    computedGetters: const [],
  );
  return const PolymorphicClassEmitter().emit(
    root: node,
    fields: {r'$Widget': fields},
    includeSentinelDeclarations: false,
  );
}

/// A concrete leaf node for a cross-library hierarchy: [className]/[cleanName]
/// in its own library ([qualifiedName]), inheriting [superTypes] and with
/// [directSubTypes] (a child in a FOREIGN library keeps the parent a local
/// leaf, so the child's interface implements the parent's).
///
/// [fields] is the node's own `ZorphyFieldIr`; the effective `PolymorphicField`
/// list (including inherited, substituted fields) is passed separately to
/// `PolymorphicClassEmitter.emit`'s map, as in the existing `_node`/`_emit`
/// pattern (the node's own ZorphyFieldIr list is empty there).
ZorphyNodeIr _leafNode({
  required String className,
  required String qualifiedName,
  required String cleanName,
  required List<ZorphyFieldIr> fields,
  required List<ZorphyNodeIr> superTypes,
  required List<ZorphyNodeIr> directSubTypes,
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: qualifiedName,
  cleanName: cleanName,
  archetype: ArchetypeKind.entity,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: cleanName.toLowerCase(),
  principalKeyFields: const ['id'],
  fields: fields,
  typeParameters: typeParameters,
  computedGetters: const [],
);

void main() {
  group('copyWith carrier casts', () {
    test('a non-nullable Object field is not cast to Object', () {
      // The `== null` check promoted `payload` to `Object`: the cast cannot
      // narrow, and `dart analyze --fatal-infos` reports it as
      // `unnecessary_cast` (#1160).
      final code = _emit(const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'payload', type: 'Object'),
      ]);

      expect(
        code,
        contains('payload: payload == null ? _value.payload : payload'),
      );
      expect(code, isNot(contains('payload as Object')));
    });

    test('a non-nullable typed field still casts to its declared type', () {
      // Skipping the cast is only correct for the top type: `Object?` to
      // `String` genuinely narrows.
      final code = _emit(const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'label', type: 'String'),
      ]);

      expect(
        code,
        contains('label: label == null ? _value.label : label as String'),
      );
    });

    test('a nullable Object? field keeps the sentinel form and no cast', () {
      // `_zorphyCopyWithIdentical` does not promote, but the target is the
      // top type `Object?`, which no cast can narrow either (#1152).
      final code = _emit(const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'note', type: 'Object', isNullable: true),
      ]);

      expect(code, contains('note: _zorphyCopyWithIdentical(note, _sentinel)'));
      expect(code, isNot(contains('note as Object?')));
    });
  });

  group('skipped-member diagnostics', () {
    // #1269: the skip messages moved from `print` to `package:logging`, so
    // the mirror asserts the logger name and the level, not just the text.

    test(
      'a colliding variant factory is reported on the emission logger',
      () async {
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(subscription.cancel);

        _emitUnion(
          variantFactories: const [
            ZorphyVariantFactoryIr(
              name: 'descriptor',
              variantClassName: r'$WidgetVariant',
            ),
          ],
        );
        await pumpEventQueue();

        final diagnostics = records.where(
          (record) => record.loggerName == 'zorphy.emission',
        );
        final record = diagnostics.firstWhere(
          (record) => record.message.toString().contains('skipped member'),
        );
        expect(record.level, Level.WARNING);
        expect(record.message, contains('skipped member "descriptor"'));
      },
    );

    test(
      'an unnamed body factory is reported on the emission logger',
      () async {
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(subscription.cancel);

        _emitUnion(
          userMembers: const [
            ZorphyUserMemberIr(
              name: '',
              isFactory: true,
              returnType: null,
              typeParameters: [],
              parameters: [],
              bodySource: '',
              bodyIsLambda: false,
            ),
          ],
        );
        await pumpEventQueue();

        final diagnostics = records.where(
          (record) => record.loggerName == 'zorphy.emission',
        );
        final record = diagnostics.firstWhere(
          (record) => record.message.toString().contains(
            'skipped unnamed body factory',
          ),
        );
        expect(record.level, Level.WARNING);
      },
    );
  });

  group('issue #1388 review follow-ups — generic strictness & child compatibility', () {
    test(
      'a bounded type-parameter field stays strict (not widened to Object?)',
      () {
        // Box<T extends num> with `T? staleData`: the classifier must recognize
        // T (the bounded declaration) and keep the strict interface parameter,
        // not widen it to `Object? = _sentinel` (review finding on #1388).
        final emitted = _genericEmit(
          ['T extends num'],
          [
            const PolymorphicField(name: 'id', type: 'String'),
            const PolymorphicField(
              name: 'staleData',
              type: 'T',
              isNullable: true,
            ),
          ],
        );
        final iface = _interfaceBlockOf(
          emitted,
          'WidgetCopyWith<T extends num>',
        );
        expect(iface, contains('T? staleData'));
        expect(iface, isNot(contains('Object? staleData = _sentinel')));
      },
    );

    test('compound generic fields stay strict while concrete nullable fields widen', () {
      // `List<T>?` / `Map<String, T>?` reference the type parameter inside a
      // compound type and must stay strict; a concrete `String?` still widens
      // (the #1387 behavior is intact) (review finding on #1388).
      final emitted = _genericEmit(
        ['T'],
        [
          const PolymorphicField(name: 'id', type: 'String'),
          const PolymorphicField(
            name: 'items',
            type: 'List<T>',
            isNullable: true,
          ),
          const PolymorphicField(
            name: 'lookup',
            type: 'Map<String, T>',
            isNullable: true,
          ),
          const PolymorphicField(
            name: 'note',
            type: 'String',
            isNullable: true,
          ),
        ],
      );
      final iface = _interfaceBlockOf(emitted, 'WidgetCopyWith<T>');
      expect(iface, contains('List<T>? items'));
      expect(iface, contains('Map<String, T>? lookup'));
      expect(iface, isNot(contains('Object? items = _sentinel')));
      expect(iface, isNot(contains('Object? lookup = _sentinel')));
      // The concrete nullable field still widens.
      expect(iface, contains('Object? note = _sentinel'));
    });

    test('a cross-library child redeclaring a widened parent field non-nullable '
        'keeps the interface contravariant', () {
      // Parent $Shape (library base.dart) has nullable `String? nickname`, so
      // its interface widens it to `Object? nickname = _sentinel`. The child
      // $Circle (library child.dart — foreign, so the parent is a local leaf)
      // redeclares it non-nullable `String nickname` and adds `radius`. The
      // child interface must emit the inherited `nickname` as `Object?` (no
      // default) to stay a valid contravariant override of ShapeCopyWith —
      // not the narrower `String?`.
      final parentFields = <PolymorphicField>[
        const PolymorphicField(name: 'id', type: 'String'),
        const PolymorphicField(
          name: 'nickname',
          type: 'String',
          isNullable: true,
        ),
      ];
      final childFields = <PolymorphicField>[
        const PolymorphicField(
          name: 'nickname',
          type: 'String',
        ), // redeclared non-nullable
        const PolymorphicField(name: 'radius', type: 'double'),
      ];
      // Growable slot so the parent can list the child before the child exists
      // (the hierarchy is a cycle: parent.directSubTypes contains the child and
      // the child's superTypes contains the parent).
      final childSlots = <ZorphyNodeIr>[];
      final parent = _leafNode(
        className: r'$Shape',
        qualifiedName: r'package:fixture/base.dart#$Shape',
        cleanName: 'Shape',
        fields: const <ZorphyFieldIr>[],
        superTypes: const [],
        directSubTypes: childSlots,
      );
      final child = _leafNode(
        className: r'$Circle',
        qualifiedName: r'package:fixture/child.dart#$Circle', // foreign library
        cleanName: 'Circle',
        fields: const <ZorphyFieldIr>[],
        superTypes: [parent],
        directSubTypes: const [],
      );
      childSlots.add(child);
      final emitted = const PolymorphicClassEmitter().emit(
        root: parent,
        fields: {r'$Shape': parentFields, r'$Circle': childFields},
        includeSentinelDeclarations: false,
      );

      final parentIface = _interfaceBlockOf(emitted, 'ShapeCopyWith');
      expect(parentIface, contains('Object? nickname = _sentinel'));

      final childIface = _interfaceBlockOf(emitted, 'CircleCopyWith');
      expect(childIface, contains('implements ShapeCopyWith'));
      // The inherited widened field is Object? (no default) in the child
      // interface, not the narrower child redeclaration `String?`.
      expect(childIface, contains('Object? nickname'));
      expect(childIface, isNot(contains('Object? nickname = _sentinel')));
      expect(childIface, isNot(contains('String? nickname')));
      // A child field that NO ancestor widened keeps its concrete type: the
      // forced `Object?` widening is scoped to inherited widened names only.
      expect(childIface, contains('double? radius'));
      expect(childIface, isNot(contains('Object? radius')));
    });

    test('a widened ancestor TYPE-PARAMETER field does not force the child '
        'interface to Object?', () {
      final parentFields = <PolymorphicField>[
        const PolymorphicField(name: 'staleData', type: 'T', isNullable: true),
      ];
      final childFields = <PolymorphicField>[
        const PolymorphicField(name: 'staleData', type: 'String'),
      ];
      final childSlots = <ZorphyNodeIr>[];
      final parent = _leafNode(
        className: r'$Box',
        qualifiedName: r'package:fixture/base.dart#$Box',
        cleanName: 'Box',
        fields: const <ZorphyFieldIr>[],
        superTypes: const [],
        directSubTypes: childSlots,
        typeParameters: const ['T'],
      );
      final child = _leafNode(
        className: r'$Child',
        qualifiedName: r'package:fixture/child.dart#$Child',
        cleanName: 'Child',
        fields: const <ZorphyFieldIr>[],
        superTypes: [parent],
        directSubTypes: const [],
        typeParameters: const ['T'],
      );
      childSlots.add(child);
      final emitted = const PolymorphicClassEmitter().emit(
        root: parent,
        fields: {r'$Box': parentFields, r'$Child': childFields},
        includeSentinelDeclarations: false,
      );

      final childIface = _interfaceBlockOf(emitted, 'ChildCopyWith');
      // `T?` is a type-parameter field, so the ancestor never widened it and
      // the child keeps its own concrete parameter instead of `Object?`.
      expect(childIface, contains('String? staleData'));
      expect(childIface, isNot(contains('Object? staleData')));
    });
  });

  group('carrier and value members', () {
    test('the leaf class emits the value-method set', () {
      final code = _emit(const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'label', type: 'String'),
      ]);

      expect(code, contains('bool operator ==(Object other)'));
      expect(code, contains('int get hashCode'));
      expect(code, contains('String toString()'));
      expect(code, contains('WidgetCopyWith get copyWith'));
    });

    test('the carrier implements the interface and overrides call', () {
      final code = _emit(const [PolymorphicField(name: 'id', type: 'String')]);

      expect(code, contains('_WidgetCopyWith implements WidgetCopyWith'));
      expect(code, contains('@override\n  Widget call({Object? id})'));
    });
  });
}
