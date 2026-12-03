// Unit tests for the `@ZorphyIntent` surface emitter (ISSUE-014, #189, #232).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emitters/intent_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _field(
  String name,
  String type, {
  bool nullable = false,
  bool isEnum = false,
}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable, isEnum: isEnum);

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  bool sealedRoot = false,
  bool concreteLeaf = true,
  bool? replaySafe,
  String? discriminatorValue,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
}) {
  return ZorphyNodeIr(
    className: className,
    qualifiedName: 'test.dart#$className',
    cleanName: concreteTypeName(className),
    archetype: archetype,
    isSealedRoot: sealedRoot,
    isAbstractIntermediate: !sealedRoot && !concreteLeaf,
    isConcreteLeaf: concreteLeaf,
    replaySafe: replaySafe,
    superTypes: superTypes,
    directSubTypes: directSubTypes,
    allConcreteLeaves: const [],
    discriminatorKey: 'discriminator',
    discriminatorValue:
        discriminatorValue ?? concreteTypeName(className).toLowerCase(),
    fields: fields,
    typeParameters: const [],
  );
}

/// A standalone intent with one required and one nullable payload field.
final inspect = _node(
  r'$InspectProductIntent',
  archetype: ArchetypeKind.intent,
  discriminatorValue: 'inspect_product',
  fields: [
    _field('productId', 'String'),
    _field('note', 'String', nullable: true),
  ],
);

PolymorphicIr _ir(List<ZorphyNodeIr> roots) => PolymorphicIr(
  nodes: {
    for (final n in roots) n.qualifiedName: n,
    for (final n in roots)
      for (final sub in n.directSubTypes) sub.qualifiedName: sub,
  },
  roots: roots,
  diagnostics: const [],
);

String _emit(List<ZorphyNodeIr> roots) =>
    IntentEmitter().emitIntents(_ir(roots));

void main() {
  group('IntentEmitter', () {
    test('an IR without intent roots emits nothing', () {
      final entity = _node(
        r'$Product',
        archetype: ArchetypeKind.entity,
        fields: [_field('id', 'String')],
      );
      expect(_emit([entity]), isEmpty);
    });

    test('the owning library must import the annotation package at the '
        'contracted URL', () {
      // The emitted fragment is a part-file body with NO directives; the
      // Owning library supplies `annotationImportUrl` so `ZorphyIntentBase`
      // and `ZorphyIntentDigest` resolve. The URL is a public contract — a
      // typo here silently breaks every consuming library's resolution.
      expect(
        annotationImportUrl,
        'package:zorphy_annotation/zorphy_annotation.dart',
      );
    });

    test('emits a concrete leaf class implementing ZorphyIntentBase', () {
      final code = _emit([inspect]);
      expect(
        code,
        contains('class InspectProductIntent implements ZorphyIntentBase {'),
      );
      expect(code, isNot(contains('abstract class InspectProduct')));
      expect(code, isNot(contains('sealed class InspectProduct')));
    });

    test('payload fields are final with nullability spelled out', () {
      final code = _emit([inspect]);
      expect(code, contains('final String productId;'));
      expect(code, contains('final String? note;'));
    });

    test('constructor makes non-nullables required named and nullables '
        'optional', () {
      final code = _emit([inspect]);
      expect(
        code,
        contains('InspectProductIntent({required this.productId, this.note});'),
      );
    });

    test('intentName getter emits the discriminator value verbatim', () {
      final code = _emit([inspect]);
      expect(code, contains("String get intentName => 'inspect_product';"));
    });

    test('replaySafe getter emits the node decision, null meaning false', () {
      final code = _emit([inspect]);
      expect(code, contains('bool get replaySafe => false;'));
      final safe = _emit([
        _node(
          r'$PingIntent',
          archetype: ArchetypeKind.intent,
          replaySafe: true,
          discriminatorValue: 'ping',
        ),
      ]);
      expect(safe, contains('bool get replaySafe => true;'));
      final unsafe = _emit([
        _node(
          r'$PongIntent',
          archetype: ArchetypeKind.intent,
          replaySafe: false,
          discriminatorValue: 'pong',
        ),
      ]);
      expect(unsafe, contains('bool get replaySafe => false;'));
    });

    test('sealed root is sealed; its leaf implements the root', () {
      final leaf = _node(
        r'$DeleteProductIntent',
        archetype: ArchetypeKind.intent,
        discriminatorValue: 'delete_product',
        superTypes: [
          _node(
            r'$AdminIntent',
            archetype: ArchetypeKind.intent,
            sealedRoot: true,
            concreteLeaf: false,
            discriminatorValue: 'admin',
          ),
        ],
      );
      // Share the SAME intermediate node instance root->leaf.
      final root = _node(
        r'$AdminIntent',
        archetype: ArchetypeKind.intent,
        sealedRoot: true,
        concreteLeaf: false,
        discriminatorValue: 'admin',
        directSubTypes: [leaf],
      );
      final code = _emit([root]);
      expect(
        code,
        contains('sealed class AdminIntent implements ZorphyIntentBase {'),
      );
      expect(
        code,
        contains(
          'class DeleteProductIntent implements ZorphyIntentBase, AdminIntent {',
        ),
      );
    });

    test('an abstract intermediate with subtypes (non-sealed) is abstract', () {
      final leaf = _node(
        r'$InnerIntent',
        archetype: ArchetypeKind.intent,
        discriminatorValue: 'inner',
      );
      final mid = _node(
        r'$MiddleIntent',
        archetype: ArchetypeKind.intent,
        concreteLeaf: false,
        discriminatorValue: 'middle',
        directSubTypes: [leaf],
      );
      final code = _emit([mid]);
      expect(code, contains('abstract class MiddleIntent'));
      expect(code, contains('class InnerIntent'));
    });

    test(
      'toWire carries the depth guard, the discriminator, and the payload',
      () {
        final code = _emit([inspect]);
        expect(
          code,
          contains(
            'Map<String, Object?> toWire({int depth = 0, int maxDepth = 64})',
          ),
        );
        expect(code, contains('max_depth_exceeded'));
        expect(code, contains("'discriminator': intentName"));
        expect(code, contains("'productId': this.productId"));
      },
    );

    test('intentDigest folds intentName and the payload map', () {
      final code = _emit([inspect]);
      expect(
        code,
        contains('String intentDigest() => ZorphyIntentDigest.compute('),
      );
      expect(code, contains('intentName,'));
      expect(code, contains("'productId': this.productId"));
    });

    test('a redeclared field appears once (nearest wins)', () {
      final parent = _node(
        r'$BaseIntent',
        archetype: ArchetypeKind.intent,
        concreteLeaf: false,
        discriminatorValue: 'base',
        fields: [_field('id', 'String')],
      );
      final leaf = _node(
        r'$LeafIntent',
        archetype: ArchetypeKind.intent,
        discriminatorValue: 'leaf',
        superTypes: [parent],
        fields: [_field('id', 'String'), _field('extra', 'int')],
        directSubTypes: const [],
      );
      final code = _emit([leaf]);
      expect(RegExp(r'final String id;').allMatches(code).length, 1);
      expect(code, contains('required this.id'));
      expect(code, contains('required this.extra'));
    });

    test(
      'a leaf reachable twice within one root hierarchy is declared once',
      () {
        // Diamond under a single root: both intermediates implement the same
        // leaf — the BFS `seen` set must emit the leaf class only once.
        final leaf = _node(
          r'$SharedIntent',
          archetype: ArchetypeKind.intent,
          discriminatorValue: 'shared',
          fields: [_field('v', 'String')],
        );
        final a = _node(
          r'$BranchAIntent',
          archetype: ArchetypeKind.intent,
          concreteLeaf: false,
          discriminatorValue: 'branch_a',
          directSubTypes: [leaf],
        );
        final b = _node(
          r'$BranchBIntent',
          archetype: ArchetypeKind.intent,
          concreteLeaf: false,
          discriminatorValue: 'branch_b',
          directSubTypes: [leaf],
        );
        final root = _node(
          r'$RootIntent',
          archetype: ArchetypeKind.intent,
          concreteLeaf: false,
          discriminatorValue: 'root',
          directSubTypes: [a, b],
        );
        final code = _emit([root]);
        expect(
          RegExp(r'class SharedIntent implements').allMatches(code).length,
          1,
        );
        expect(
          RegExp(r'class BranchAIntent implements').allMatches(code).length,
          1,
        );
      },
    );
  });
}
