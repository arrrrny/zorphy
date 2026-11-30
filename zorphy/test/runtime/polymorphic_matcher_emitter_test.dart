// Unit tests for the exhaustive `when` / `maybeWhen` matcher emitter
// (issue #231).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_matcher_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _field(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  bool isUnion = false,
  bool concreteLeaf = true,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<String> typeParameters = const [],
}) {
  return ZorphyNodeIr(
    className: className,
    qualifiedName: 'test.dart#$className',
    cleanName: concreteTypeName(className),
    archetype: archetype,
    isUnion: isUnion,
    isSealedRoot: false,
    isAbstractIntermediate: !concreteLeaf,
    isConcreteLeaf: concreteLeaf,
    superTypes: superTypes,
    directSubTypes: directSubTypes,
    allConcreteLeaves: const [],
    discriminatorKey: 'discriminator',
    discriminatorValue: concreteTypeName(className).toLowerCase(),
    fields: fields,
    typeParameters: typeParameters,
  );
}

/// The issue's canonical union: a non-generic root over two concrete leaves.
ZorphyNodeIr asyncStatus() {
  final loading = _node(
    r'$Loading',
    archetype: ArchetypeKind.value,
    fields: [_field('at', 'DateTime')],
  );
  final ready = _node(
    r'$Ready',
    archetype: ArchetypeKind.value,
    fields: [_field('payload', 'String')],
  );
  return _node(
    r'$AsyncStatus',
    archetype: ArchetypeKind.value,
    isUnion: true,
    concreteLeaf: false,
    directSubTypes: [loading, ready],
  );
}

String _emit(ZorphyNodeIr root) =>
    const PolymorphicMatcherEmitter().emit(root: root, fields: {});

void main() {
  group('PolymorphicMatcherEmitter', () {
    test('declines a non-union root', () {
      final entity = _node(
        r'$Plain',
        archetype: ArchetypeKind.entity,
        concreteLeaf: false,
      );
      expect(_emit(entity), isEmpty);
    });

    test('declines a union root that is its own concrete leaf', () {
      final standalone = _node(
        r'$Solo',
        archetype: ArchetypeKind.value,
        isUnion: true,
        fields: [_field('id', 'String')],
      );
      expect(_emit(standalone), isEmpty);
    });

    test('emits the extension named <Root>WhenE over the root', () {
      final code = _emit(asyncStatus());
      expect(code, contains('extension AsyncStatusWhenE on AsyncStatus {'));
      expect(
        PolymorphicMatcherEmitter.extensionName(r'$AsyncStatus'),
        'AsyncStatusWhenE',
      );
    });

    test('when takes one required callback per arm and switches on this', () {
      final code = _emit(asyncStatus());
      expect(code, contains('T when<T>'));
      expect(code, contains('required T Function(Loading) loading'));
      expect(code, contains('required T Function(Ready) ready'));
      expect(code, contains('switch (this)'));
      expect(code, contains('Loading value => loading(value)'));
      expect(code, contains('Ready value => ready(value)'));
    });

    test('maybeWhen has optional callbacks plus a required orElse', () {
      final code = _emit(asyncStatus());
      expect(code, contains('T maybeWhen<T>'));
      expect(code, contains('T Function(Loading)? loading'));
      expect(code, contains('T Function(Ready)? ready'));
      expect(code, contains('required T Function() orElse'));
      expect(code, contains('final self = this;'));
      expect(code, contains('if (self is Loading)'));
      expect(code, contains('final callback = ready;'));
      expect(
        code,
        contains('return callback == null ? orElse() : callback(self);'),
      );
      expect(code, contains('return orElse();'));
    });

    test('a duplicated variant class arms exactly one callback', () {
      final leaf = _node(
        r'$Loading',
        archetype: ArchetypeKind.value,
        fields: [_field('at', 'DateTime')],
      );
      final root = _node(
        r'$AsyncStatus',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        directSubTypes: [leaf, leaf],
      );
      final code = _emit(root);
      expect(
        RegExp(r'Loading value => loading\(value\)').allMatches(code).length,
        1,
      );
      expect(code, isNot(contains('loading2')));
    });

    test('a reserved callback name moves aside with a numeric suffix', () {
      // Variants literally named `Value` and `Value2`: `value` is reserved for
      // the switch patterns, so the callbacks collide-and-suffix — `value2`,
      // then (since `value2` is now used) `value22`, the suffix always applied
      // to the current base name.
      final value = _node(
        r'$Value',
        archetype: ArchetypeKind.value,
        fields: [_field('v', 'String')],
      );
      final value2 = _node(
        r'$Value2',
        archetype: ArchetypeKind.value,
        fields: [_field('w', 'String')],
      );
      final root = _node(
        r'$Holder',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        directSubTypes: [value, value2],
      );
      final code = _emit(root);
      expect(code, contains('required T Function(Value) value2'));
      expect(code, contains('Value value => value2(value)'));
      expect(code, contains('required T Function(Value2) value22'));
      expect(code, contains('Value2 value => value22(value)'));
    });

    test('a pruned variant (generic root, non-generic leaf) withholds the '
        'whole matcher', () {
      final badLeaf = _node(
        r'$Broken',
        archetype: ArchetypeKind.value,
        fields: [_field('x', 'String')],
      );
      final goodLeaf = _node(
        r'$Filled',
        archetype: ArchetypeKind.value,
        typeParameters: ['T'],
        fields: [_field('y', 'T')],
      );
      final root = _node(
        r'$Slice',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        typeParameters: ['T'],
        directSubTypes: [badLeaf, goodLeaf],
      );
      expect(_emit(root), isEmpty);
    });

    test(
      'a leaf with mismatched type-parameter arity withholds the matcher',
      () {
        final leaf = _node(
          r'$Odd',
          archetype: ArchetypeKind.value,
          typeParameters: ['T'],
          fields: [_field('x', 'T')],
        );
        final root = _node(
          r'$Pair',
          archetype: ArchetypeKind.value,
          isUnion: true,
          concreteLeaf: false,
          directSubTypes: [leaf],
        );
        expect(_emit(root), isEmpty);
      },
    );

    test('a variant with a narrower bound than the root refuses to arm', () {
      final narrow = _node(
        r'$Narrow',
        archetype: ArchetypeKind.value,
        typeParameters: ['T extends int'],
        fields: [_field('x', 'T')],
      );
      final root = _node(
        r'$Bounded',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        typeParameters: ['T extends num'],
        directSubTypes: [narrow],
      );
      expect(_emit(root), isEmpty);
    });

    test('a generic root binds its parameters positionally in every arm', () {
      final data = _node(
        r'$SliceData',
        archetype: ArchetypeKind.value,
        typeParameters: ['U'],
        fields: [_field('value', 'T')],
      );
      final error = _node(
        r'$SliceError',
        archetype: ArchetypeKind.value,
        typeParameters: ['U'],
        fields: [_field('message', 'String')],
      );
      final root = _node(
        r'$Slice',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        typeParameters: ['T'],
        directSubTypes: [data, error],
      );
      final code = _emit(root);
      expect(code, contains('extension SliceWhenE<T> on Slice<T> {'));
      // The root's `T` is taken, so the result parameter moves to TResult.
      expect(code, contains('when<TResult>'));
      expect(code, contains('TResult Function(SliceData<T>) sliceData'));
      expect(code, contains('SliceData<T> value => sliceData(value)'));
      expect(code, contains('TResult Function(SliceError<T>)? sliceError'));
    });

    test('a two-parameter root joins its arguments with ", "', () {
      final leaf = _node(
        r'$PairData',
        archetype: ArchetypeKind.value,
        typeParameters: ['A', 'B'],
        fields: [_field('x', 'A'), _field('y', 'B')],
      );
      final root = _node(
        r'$Pair',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        typeParameters: ['T', 'U'],
        directSubTypes: [leaf],
      );
      final code = _emit(root);
      expect(code, contains('extension PairWhenE<T, U> on Pair<T, U> {'));
      expect(code, contains('PairData<T, U> value => pairData(value)'));
    });

    test('every fixed result-name candidate taken mints TResult2', () {
      final leaf = _node(
        r'$Quad',
        archetype: ArchetypeKind.value,
        typeParameters: ['A', 'B', 'C', 'D'],
        fields: [_field('x', 'A')],
      );
      final root = _node(
        r'$Root',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        typeParameters: ['T', 'TResult', 'TValue', 'TOut'],
        directSubTypes: [leaf],
      );
      final code = _emit(root);
      expect(code, contains('TResult2 when<TResult2>'));
    });
  });
}
