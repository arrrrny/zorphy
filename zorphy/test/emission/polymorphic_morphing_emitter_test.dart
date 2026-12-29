// Paired pure-unit test for
// zorphy/lib/src/emission/polymorphic_morphing_emitter.dart (AGENTS.md §3.9).
//
// The emitter is a pure AST/code_builder emitter: it builds one `changeTo<Target>`
// extension per concrete leaf of a hierarchy, copying shared fields by
// reference, asking for target-owned fields, and offering an optional override
// for a shared nullable field. These tests drive it directly with a hand-built
// node set and assert the emitted surface — no compiler, no build_runner, no
// I/O. They are the paired test the mutation registry was missing; the emitter
// sits in zorphy/mutation-exclusions.txt on a "spawns a compiler" claim that
// is false (the file imports no dart:io and spawns nothing).
//
// A method is withheld (the extension carries no such method) when the target
// is generic under a source of a different arity, or when a target type
// parameter's bound the source's bound does not satisfy — both fail closed so
// no body is emitted that cannot compile.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_morphing_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _fixture = r'package:fixture/fixture.dart#';

ZorphyNodeIr _leaf(
  String className,
  String cleanName, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: r'$' + className,
  qualifiedName: '$_fixture\$$className',
  cleanName: cleanName,
  archetype: ArchetypeKind.entity,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: cleanName.toLowerCase(),
  principalKeyFields: const [],
  fields: const <ZorphyFieldIr>[],
  typeParameters: typeParameters,
  computedGetters: const [],
);

/// A sealed entity root carrying [leaves] as its concrete siblings.
ZorphyNodeIr _root(
  List<ZorphyNodeIr> leaves, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: r'$Status',
  qualifiedName: '$_fixture\$Status',
  cleanName: 'Status',
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: true,
  isConcreteLeaf: false,
  superTypes: const [],
  directSubTypes: leaves,
  allConcreteLeaves: leaves,
  discriminatorKey: 'kind',
  discriminatorValue: 'status',
  principalKeyFields: const ['id'],
  fields: const [],
  typeParameters: typeParameters,
  computedGetters: const [],
);

const _morphing = PolymorphicMorphingEmitter();

void main() {
  group('PolymorphicMorphingEmitter.emit — the changeTo extensions', () {
    test('emits a changeTo per direction, copying shared fields by reference '
        'and asking for target-owned ones', () {
      // Loading{value, note?} and Ready{value, extra, note?} share `value`
      // (non-null, by reference) and `note` (nullable, optional override);
      // `extra` is target-owned on Ready only.
      final loading = _leaf('Loading', 'Loading');
      final ready = _leaf('Ready', 'Ready');
      final root = _root([loading, ready]);
      final fields = <String, List<PolymorphicField>>{
        r'$Status': const [],
        r'$Loading': [
          const PolymorphicField(name: 'value', type: 'String'),
          const PolymorphicField(name: 'note', type: 'String?', isNullable: true),
        ],
        r'$Ready': [
          const PolymorphicField(name: 'value', type: 'String'),
          const PolymorphicField(name: 'extra', type: 'int'),
          const PolymorphicField(name: 'note', type: 'String?', isNullable: true),
        ],
      };

      final code = _morphing.emit(root: root, fields: fields);

      // One extension per source leaf, with a method to every other leaf.
      expect(code, contains('extension ReadyMorphing on Ready'));
      expect(code, contains('Loading changeToLoading('));
      expect(code, contains('Loading.fromTrusted(value: value, note: note ?? this.note)'));

      expect(code, contains('extension LoadingMorphing on Loading'));
      expect(code, contains('Ready changeToReady('));
      // The target-owned `extra` is a required parameter; the shared nullable
      // `note` is an optional override falling back to the receiver. The
      // formatter wraps the 3-argument `fromTrusted` across lines, so assert
      // the parts, not the one-line call.
      expect(code, contains('required int extra'));
      expect(code, contains('String? note'));
      expect(code, contains('value: value'));
      expect(code, contains('extra: extra'));
      expect(code, contains('note: note ?? this.note'));

      // Shared fields are copied BY REFERENCE — the body passes the receiver's
      // getter verbatim (`value: value`), never a clone/copyWith.
      expect(code, contains('value: value'));
      expect(code, isNot(contains('copyWith')));
      expect(code, isNot(contains('clone')));
    });

    test('a hierarchy with fewer than two emittable leaves emits the empty '
        'string', () {
      final only = _leaf('Only', 'Only');
      final root = _root([only]);
      expect(
        _morphing.emit(
          root: root,
          fields: {r'$Status': const [], r'$Only': const [
            PolymorphicField(name: 'value', type: 'String'),
          ]},
        ),
        '',
        reason: 'a single leaf has no sibling to morph to',
      );
    });

    test('a generic target under a source of a different arity withholds that '
        'direction (fail-closed)', () {
      // Source A (0 params) -> target B<U> (1 param): the target is generic
      // but the source is not, so the target constructor cannot bind the
      // source's (absent) parameters — the A->B method is withheld. The
      // reverse (B->A) is fine and still emitted.
      final a = _leaf('A', 'A', typeParameters: const []);
      final b = _leaf('B', 'B', typeParameters: const ['U']);
      final root = _root([a, b]);
      final fields = <String, List<PolymorphicField>>{
        r'$Status': const [],
        r'$A': const [PolymorphicField(name: 'value', type: 'String')],
        r'$B': const [PolymorphicField(name: 'value', type: 'String')],
      };

      final code = _morphing.emit(root: root, fields: fields);

      // B -> A is emitted (B is the source there, A the non-generic target),
      // but A -> B (generic target under a non-generic source) is withheld.
      // The generic source's extension carries its type parameter.
      expect(code, contains('extension BMorphing<U> on B<U>'));
      expect(code, contains('A changeToA('));
      expect(
        code,
        isNot(contains('changeToB')),
        reason: 'a generic target under a non-generic source must be withheld',
      );
    });

    test('a target bound the source bound does not satisfy withholds that '
        'direction (fail-closed)', () {
      // Broad<T extends num> -> Narrow<T extends int>: the method would return
      // Narrow<T> with T only known to be num, which does not satisfy int —
      // a type_argument_not_matching_bounds in every build. Withheld. The
      // reverse (Narrow -> Broad) is emitted.
      final broad = _leaf('Broad', 'Broad', typeParameters: const ['T extends num']);
      final narrow = _leaf('Narrow', 'Narrow', typeParameters: const ['T extends int']);
      final root = _root([broad, narrow], typeParameters: const ['T']);
      final fields = <String, List<PolymorphicField>>{
        r'$Status': const [],
        r'$Broad': const [PolymorphicField(name: 'value', type: 'T')],
        r'$Narrow': const [PolymorphicField(name: 'value', type: 'T')],
      };

      final code = _morphing.emit(root: root, fields: fields);

      // The unsound direction (looser source -> narrower target) is withheld:
      // the method would return Narrow<T> with T only known to be num. The
      // conservative bound checker may withhold the reverse too; what matters
      // here is that no non-compiling `changeToNarrow` is emitted.
      expect(
        code,
        isNot(contains('changeToNarrow')),
        reason: 'a target bound the source bound does not satisfy must be withheld',
      );
    });
  });
}