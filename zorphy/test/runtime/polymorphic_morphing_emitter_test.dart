// Unit tests for sibling morphing emission (issue #231).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_morphing_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

PolymorphicField _f(String name, String type, {bool nullable = false}) =>
    PolymorphicField(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  bool concreteLeaf = true,
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<String> typeParameters = const [],
}) {
  return ZorphyNodeIr(
    className: className,
    qualifiedName: 'test.dart#$className',
    cleanName: concreteTypeName(className),
    archetype: ArchetypeKind.value,
    isSealedRoot: false,
    isAbstractIntermediate: !concreteLeaf,
    isConcreteLeaf: concreteLeaf,
    superTypes: superTypes,
    directSubTypes: directSubTypes,
    allConcreteLeaves: const [],
    discriminatorKey: 'discriminator',
    discriminatorValue: concreteTypeName(className).toLowerCase(),
    fields: const [],
    typeParameters: typeParameters,
  );
}

String _emit(ZorphyNodeIr root, Map<String, List<PolymorphicField>> fields) =>
    const PolymorphicMorphingEmitter().emit(root: root, fields: fields);

/// One emitted extension's text, from its header to the next one (or EOF).
String _extensionSegment(String code, String extensionName) {
  final start = code.indexOf('extension $extensionName');
  expect(start, isNonNegative, reason: 'no $extensionName in:\n$code');
  final next = code.indexOf('extension ', start + 1);
  return code.substring(start, next < 0 ? code.length : next);
}

void main() {
  group('PolymorphicMorphingEmitter', () {
    test('a single leaf has no sibling and emits nothing', () {
      final leaf = _node(r'$Only');
      final root = _node(r'$Base', concreteLeaf: false, directSubTypes: [leaf]);
      expect(_emit(root, {}), isEmpty);
    });

    test('two field-less siblings morph both ways through fromTrusted', () {
      final loading = _node(r'$Loading');
      final ready = _node(r'$Ready');
      final root = _node(
        r'$AsyncStatus',
        concreteLeaf: false,
        directSubTypes: [loading, ready],
      );
      final code = _emit(root, {});
      expect(code, contains('extension LoadingMorphing on Loading {'));
      expect(code, contains('extension ReadyMorphing on Ready {'));
      expect(code, contains('Ready changeToReady() {'));
      expect(code, contains('return Ready.fromTrusted();'));
      expect(code, contains('Loading changeToLoading() {'));
      expect(code, contains('return Loading.fromTrusted();'));
      expect(
        PolymorphicMorphingEmitter.extensionName(r'$Ready'),
        'ReadyMorphing',
      );
    });

    test('a shared non-nullable ancestor field copies by reference', () {
      final subs = <ZorphyNodeIr>[];
      final parent = _node(
        r'$Event',
        concreteLeaf: false,
        directSubTypes: subs,
      );
      subs
        ..add(_node(r'$Click', superTypes: [parent]))
        ..add(_node(r'$Hover', superTypes: [parent]));
      final fields = {
        r'$Event': [_f('at', 'DateTime')],
      };
      final code = _emit(parent, fields);
      expect(code, contains('at: at'));
      expect(code, isNot(contains('DateTime at')));
    });

    test('a shared nullable field takes an optional override with a '
        'receiver fallback', () {
      final subs = <ZorphyNodeIr>[];
      final parent = _node(
        r'$Event',
        concreteLeaf: false,
        directSubTypes: subs,
      );
      subs
        ..add(_node(r'$Click', superTypes: [parent]))
        ..add(_node(r'$Hover', superTypes: [parent]));
      final fields = {
        r'$Event': [_f('note', 'String', nullable: true)],
      };
      final code = _emit(parent, fields);
      expect(code, contains('String? note'));
      expect(code, contains('note: note ?? this.note'));
    });

    test('a same-bare-type field pair differing only in nullability is '
        'still shared — nullable target keeps the receiver', () {
      // Nullability never blocks sharing: `String` and `String?` have the
      // same bare type once `_bareType` drops the trailing `?`. The `?` must
      // live IN THE TYPE TEXT (as the evaluated parser spells it) — an
      // `isNullable` flag alone never reaches the strip line. Without that
      // drop the pair classifies as covariant and the target's `tag` would
      // be asked as a plain optional instead of falling back.
      final a = _node(r'$Src');
      final b = _node(r'$Dst');
      final root = _node(r'$Base', concreteLeaf: false, directSubTypes: [a, b]);
      final fields = {
        r'$Src': [_f('tag', 'String')],
        r'$Dst': [_f('tag', 'String?', nullable: true)],
      };
      final code = _emit(root, fields);
      final srcSegment = _extensionSegment(code, 'SrcMorphing');
      expect(srcSegment, contains('tag: tag ?? this.tag'));
    });

    test('a non-nullable target field whose source copy is nullable is '
        'asked for', () {
      // Same bare type, so it IS shared, but the source may hold `null` while
      // the target must not — neither short branch applies, so the caller
      // must supply a value.
      final a = _node(r'$Src');
      final b = _node(r'$Dst');
      final root = _node(r'$Base', concreteLeaf: false, directSubTypes: [a, b]);
      final fields = {
        r'$Src': [_f('label', 'String', nullable: true)],
        r'$Dst': [_f('label', 'String')],
      };
      final code = _emit(root, fields);
      // Morphing is bidirectional: the Dst -> Src direction legitimately
      // emits the nullable-fallback for Src's `String? label`. Assert on the
      // Src -> Dst extension only.
      final srcSegment = _extensionSegment(code, 'SrcMorphing');
      expect(srcSegment, contains('required String label'));
      expect(srcSegment, isNot(contains('?? this.label')));
    });

    test('same-name different-type fields are not shared — asked as target '
        'declares them', () {
      final a = _node(r'$Fast');
      final b = _node(r'$Slow');
      final root = _node(r'$Base', concreteLeaf: false, directSubTypes: [a, b]);
      final fields = {
        r'$Fast': [_f('status', 'String')],
        r'$Slow': [_f('status', 'int')],
      };
      final code = _emit(root, fields);
      // Fast -> Slow asks for the target's int; Slow -> Fast asks for String.
      expect(code, contains('required int status'));
      expect(code, contains('required String status'));
    });

    test('a target-owned field is asked for, nullability decides '
        'requiredness', () {
      final a = _node(r'$Plain');
      final b = _node(r'$Extra');
      final root = _node(r'$Base', concreteLeaf: false, directSubTypes: [a, b]);
      final fields = {
        r'$Extra': [
          _f('value', 'String'),
          _f('memo', 'String', nullable: true),
        ],
      };
      final code = _emit(root, fields);
      expect(code, contains('required String value'));
      expect(code, contains('String? memo'));
      expect(code, contains('Plain changeToPlain()'));
    });

    test('a generic target with a different arity withholds the method', () {
      final src = _node(r'$Solo');
      final dst = _node(r'$Duo', typeParameters: ['T', 'U']);
      final root = _node(
        r'$Base',
        concreteLeaf: false,
        directSubTypes: [src, dst],
      );
      final code = _emit(root, {});
      expect(code, isNot(contains('changeToDuo')));
      // Solo has no remaining targets -> no extension at all; Duo's own
      // extension still exists (it can bind nothing positionally).
      expect(code, isNot(contains('extension SoloMorphing')));
    });

    test('a narrower target bound withholds the method', () {
      final src = _node(r'$BroadMorph', typeParameters: ['T extends num']);
      final dst = _node(r'$NarrowMorph', typeParameters: ['U extends int']);
      final root = _node(
        r'$Base',
        concreteLeaf: false,
        typeParameters: ['T extends num'],
        directSubTypes: [src, dst],
      );
      final code = _emit(root, {});
      expect(code, isNot(contains('changeToNarrowMorph')));
    });

    test('generics ride along: source parameters bind the target '
        'positionally', () {
      final data = _node(r'$SliceData', typeParameters: ['T']);
      final loading = _node(r'$SliceLoading', typeParameters: ['U']);
      final root = _node(
        r'$AsyncSlice',
        concreteLeaf: false,
        typeParameters: ['T'],
        directSubTypes: [data, loading],
      );
      final code = _emit(root, {});
      expect(code, contains('extension SliceDataMorphing<T> on SliceData<T>'));
      expect(code, contains('return SliceLoading<T>.fromTrusted('));
    });

    test('the leaf payload wins over an ancestor redeclaration', () {
      final subs = <ZorphyNodeIr>[];
      final parent = _node(r'$Base', concreteLeaf: false, directSubTypes: subs);
      subs
        ..add(_node(r'$Left', superTypes: [parent]))
        ..add(_node(r'$Right', superTypes: [parent]));
      final fields = {
        r'$Base': [_f('id', 'String')],
        r'$Left': [_f('id', 'int')],
      };
      final code = _emit(parent, fields);
      // Right -> Left constructs Left's payload: `id` is Left's int, not the
      // ancestor String. Left -> Right asks the target String instead.
      expect(code, contains('required int id'));
      expect(code, contains('required String id'));
    });
  });
}
