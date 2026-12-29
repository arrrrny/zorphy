// Paired pure-unit test for
// zorphy/lib/src/emission/polymorphic_matcher_emitter.dart (AGENTS.md §3.9).
//
// The emitter is a pure AST/code_builder emitter: it builds a `when` /
// `maybeWhen` extension for a v3 union root and formats it through
// ZorphyEmitter. These tests drive it directly with a hand-built
// `PolymorphicIr`-shaped node set and assert the emitted surface — no compiler,
// no build_runner, no I/O. They are the paired test the mutation registry was
// missing: without them the emitter's mutants were never graded (it sat in
// zorphy/mutation-exclusions.txt on a "spawns a compiler" claim that is false —
// the file imports no dart:io and spawns nothing).
//
// The refusals are fail-closed on purpose: a root that is not a union, a root
// that is its own concrete leaf, a union with no variants, or a variant set
// that cannot be armed exhaustively (a variant whose arity does not match the
// root) all emit the empty string rather than a non-exhaustive switch.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_matcher_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _fixture = r'package:fixture/fixture.dart#';

/// A concrete union variant leaf. The matcher names variants by cleanName and
/// arms them with the ROOT's type parameters, so the leaf's own parameters must
/// mirror the root's for an armable set.
ZorphyNodeIr _leaf(
  String className,
  String cleanName, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: r'$' + className,
  qualifiedName: '$_fixture\$$className',
  cleanName: cleanName,
  archetype: ArchetypeKind.value,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: cleanName.toLowerCase(),
  principalKeyFields: const [],
  fields: const [],
  typeParameters: typeParameters,
  computedGetters: const [],
);

/// A sealed union root carrying [leaves] as its concrete variants.
ZorphyNodeIr _unionRoot(
  List<ZorphyNodeIr> leaves, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: r'$AsyncStatus',
  qualifiedName: '$_fixture\$AsyncStatus',
  cleanName: 'AsyncStatus',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: false,
  isUnion: true,
  superTypes: const [],
  directSubTypes: leaves,
  allConcreteLeaves: leaves,
  discriminatorKey: 'kind',
  discriminatorValue: 'async_status',
  principalKeyFields: const [],
  fields: const [],
  typeParameters: typeParameters,
  computedGetters: const [],
);

/// The (unused-by-the-emitter, but uniform) field map the composer passes.
/// The matcher names types, not fields, so this is a realistic non-empty map.
Map<String, List<PolymorphicField>> _fieldsFor(List<ZorphyNodeIr> nodes) => {
  for (final node in nodes)
    node.className: [
      PolymorphicField(name: 'value', type: 'String'),
    ],
};

const _matcher = PolymorphicMatcherEmitter();

void main() {
  group('PolymorphicMatcherEmitter.emit — the when/maybeWhen extension', () {
    test('a two-variant union emits both methods with one arm per variant',
        () {
      final loading = _leaf('Loading', 'Loading');
      final ready = _leaf('Ready', 'Ready');
      final root = _unionRoot([loading, ready]);

      final code = _matcher.emit(
        root: root,
        fields: _fieldsFor([root, loading, ready]),
      );

      // The extension lives on the root and carries both matchers.
      expect(code, contains('extension AsyncStatusWhenE on AsyncStatus'));
      expect(code, contains('when<T>'));
      expect(code, contains('maybeWhen<T>'));
      // One required callback per variant in `when`, named lower-first.
      expect(code, contains('required T Function(Loading) loading'));
      expect(code, contains('required T Function(Ready) ready'));
      // The switch is exhaustive over the closed variant set.
      expect(code, contains('switch (this)'));
      expect(code, contains('Loading value => loading(value)'));
      expect(code, contains('Ready value => ready(value)'));
      // maybeWhen: optional callbacks plus the required orElse fallback.
      expect(code, contains('orElse'));
      expect(code, contains('if (self is Loading)'));
      expect(code, contains('return orElse();'));
    });

    test('a non-union root emits the empty string (fail-closed)', () {
      // An entity hierarchy is not a matcher surface — the patch/mock family
      // already covers it.
      final entity = ZorphyNodeIr(
        className: r'$Order',
        qualifiedName: '$_fixture\$Order',
        cleanName: 'Order',
        archetype: ArchetypeKind.entity,
        isSealedRoot: true,
        isAbstractIntermediate: true,
        isConcreteLeaf: false,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: 'order',
        principalKeyFields: const ['id'],
        fields: const [],
        typeParameters: const [],
        computedGetters: const [],
      );
      expect(
        _matcher.emit(root: entity, fields: const {}),
        '',
        reason: 'a non-union root must not emit a matcher',
      );
    });

    test('a root that is its own concrete leaf emits the empty string', () {
      final leaf = _leaf('Only', 'Only');
      expect(
        _matcher.emit(root: leaf, fields: _fieldsFor([leaf])),
        '',
        reason: 'a concrete leaf has no variants to match',
      );
    });

    test('a union with no variants emits the empty string', () {
      final root = _unionRoot(const []);
      expect(
        _matcher.emit(root: root, fields: const {}),
        '',
        reason: 'a union with no variants has nothing to arm',
      );
    });

    test('a variant named Value / OrElse gets a suffixed callback so the '
        'emitted body still compiles', () {
      final value = _leaf('Value', 'Value');
      final orElse = _leaf('OrElse', 'OrElse');
      final root = _unionRoot([value, orElse]);

      final code = _matcher.emit(
        root: root,
        fields: _fieldsFor([root, value, orElse]),
      );

      // The reserved names are never taken verbatim: `value` -> value2 and
      // `orElse` -> orElse2, so the generated `value` binding and the orElse
      // parameter do not collide.
      expect(code, contains('value2'));
      expect(code, contains('orElse2'));
      // The switch binds each arm to its own suffixed callback.
      expect(code, contains('Value value => value2(value)'));
      expect(code, contains('OrElse value => orElse2(value)'));
    });

    test('a generic root picks a non-clashing result type parameter and arms '
        'variants with the root type arguments', () {
      final leaf = _leaf('Leaf', 'Leaf', typeParameters: const ['T']);
      final root = _unionRoot([leaf], typeParameters: const ['T']);

      final code = _matcher.emit(
        root: root,
        fields: _fieldsFor([root, leaf]),
      );

      // `T` is taken by the root and the variant, so the result type is
      // TResult, not T (which would rebind inside the extension).
      expect(code, contains('when<TResult>'));
      expect(code, contains('maybeWhen<TResult>'));
      // The extension still declares the root's own parameter and arms the
      // variant with the root's argument, not the variant's raw spelling.
      expect(code, contains('extension AsyncStatusWhenE<T> on AsyncStatus<T>'));
      expect(code, contains('required TResult Function(Leaf<T>) leaf'));
    });

    test('a variant whose arity cannot match the root withholds the whole '
        'matcher (fail-closed, no non-exhaustive switch)', () {
      // Root<T> (1 param) -> Mid<T> (1 param, non-leaf) -> Leaf (0 params).
      // The leaf's arity differs from the root's, so the switch would not
      // bind it — the emitter must refuse the whole matcher.
      final leaf0 = _leaf('Leaf', 'Leaf', typeParameters: const []);
      final mid = ZorphyNodeIr(
        className: r'$Mid',
        qualifiedName: '$_fixture\$Mid',
        cleanName: 'Mid',
        archetype: ArchetypeKind.value,
        isSealedRoot: false,
        isAbstractIntermediate: true,
        isConcreteLeaf: false,
        superTypes: const [],
        directSubTypes: [leaf0],
        allConcreteLeaves: [leaf0],
        discriminatorKey: 'kind',
        discriminatorValue: 'mid',
        principalKeyFields: const [],
        fields: const [],
        typeParameters: const ['T'],
        computedGetters: const [],
      );
      final root = _unionRoot([mid], typeParameters: const ['T']);

      expect(
        _matcher.emit(root: root, fields: const {}),
        '',
        reason: 'an unarmable variant set must withhold the matcher',
      );
    });
  });
}