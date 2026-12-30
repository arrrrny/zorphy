// Paired pure-unit test for lib/src/emission/polymorphic_matcher_emitter.dart.
//
// Pins the matcher extension the emitter produces for a sealed union: a `when`
// switch with one arm per emittable concrete leaf plus a guarded `maybeWhen`
// with `orElse`, the reserved-identifier callback policy (a variant named
// `Value` must not mint a callback called `value`), the fail-closed refusals
// (non-union root, or a variant whose type-parameter arity cannot be armed
// positionally — a non-exhaustive switch would not compile), and the #1447
// withholding of the exhaustive matcher when a variant is declared outside the
// local qualified names.
//
// Built from hand-made IR (no analyzer, no temp fixture, no build_runner) so
// the emission is deterministic and pure — the whole point of keeping this file
// in the mutation ladder's fast phase (issue #1441).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_matcher_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf(
  String className, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.value,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: className.replaceAll(r'$', '').toLowerCase(),
  typeParameters: typeParameters,
);

ZorphyNodeIr _unionRoot(
  String className,
  List<ZorphyNodeIr> leaves, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: false,
  superTypes: const [],
  directSubTypes: leaves,
  allConcreteLeaves: leaves,
  discriminatorKey: 'kind',
  discriminatorValue: '',
  typeParameters: typeParameters,
  isUnion: true,
);

const _emitter = PolymorphicMatcherEmitter();
Map<String, List<PolymorphicField>> get _noFields =>
    const <String, List<PolymorphicField>>{};

void main() {
  group('PolymorphicMatcherEmitter (#1441 paired pure-unit)', () {
    test('emits a WhenE extension with a when arm per concrete leaf', () {
      final root = _unionRoot(r'$AppFailure', [
        _leaf(r'$NetworkFailure'),
        _leaf(r'$Timeout'),
      ]);
      final code = _emitter.emit(root: root, fields: _noFields);
      expect(code, contains('AppFailureWhenE'));
      expect(code, contains('when<'));
      expect(code, contains('maybeWhen<'));
      expect(code, contains('networkFailure'));
      expect(code, contains('timeout'));
      expect(code, contains('NetworkFailure value => networkFailure(value)'));
      expect(code, contains('Timeout value => timeout(value)'));
    });

    test('suffixes a callback that would collide with a reserved name', () {
      // `Value` lowercases to `value`, a reserved callback name — the emitter
      // must mint `value2` so the generated body compiles.
      final root = _unionRoot(r'$AppFailure', [
        _leaf(r'$Value'),
        _leaf(r'$Timeout'),
      ]);
      final code = _emitter.emit(root: root, fields: _noFields);
      expect(code, contains('AppFailureWhenE'));
      expect(code, contains('value2'));
      expect(code, contains('timeout'));
    });

    test('returns empty for a non-union root', () {
      // A non-union hierarchy root has no matcher surface.
      final root = ZorphyNodeIr(
        className: r'$Shape',
        cleanName: 'Shape',
        archetype: ArchetypeKind.value,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: false,
        superTypes: const [],
        directSubTypes: [_leaf(r'$Circle')],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: '',
        isUnion: false,
      );
      expect(_emitter.emit(root: root, fields: _noFields), isEmpty);
    });

    test('returns empty when a variant arity cannot be armed positionally', () {
      // Root binds one type parameter; a variant binding two cannot be armed
      // inside the extension (a non-exhaustive switch would not compile) —
      // fail closed rather than emit a broken matcher.
      final root = _unionRoot(
        r'$Root',
        [
          _leaf(r'$Pair', typeParameters: ['A', 'B']),
        ],
        typeParameters: ['T'],
      );
      expect(_emitter.emit(root: root, fields: _noFields), isEmpty);
    });

    test('withholds the exhaustive matcher when a variant is foreign (#1447)',
        () {
      // File-qualified node shape (the withholding logic keys on the qualified
      // name and the synthetic-leaf flags), as the clean-master pair used.
      ZorphyNodeIr leaf(String qn, String clean) => ZorphyNodeIr(
        className: '\$$clean',
        qualifiedName: qn,
        cleanName: clean,
        archetype: ArchetypeKind.value,
        isSealedRoot: false,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: clean.toLowerCase(),
        isUnion: true,
        isSyntheticLeaf: true,
      );

      final local = leaf(r'alpha.dart#$Local', 'Local');
      final foreign = leaf(r'beta.dart#$Foreign', 'Foreign');
      final root = ZorphyNodeIr(
        className: r'$Root',
        qualifiedName: r'alpha.dart#$Root',
        cleanName: 'Root',
        archetype: ArchetypeKind.value,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: false,
        superTypes: const [],
        directSubTypes: [local, foreign],
        allConcreteLeaves: [local, foreign],
        discriminatorKey: 'kind',
        discriminatorValue: 'root',
        isUnion: true,
      );
      final ir = PolymorphicIr(
        nodes: {
          root.qualifiedName: root,
          local.qualifiedName: local,
          foreign.qualifiedName: foreign,
        },
        roots: [root],
        diagnostics: const [],
      );
      // The foreign variant is outside the local qualified names → withhold.
      final withheld = PolymorphicMatcherEmitter.withEmitter(
        ZorphyEmitter(),
        localQualNames: {r'alpha.dart#$Root', r'alpha.dart#$Local'},
        classIr: ir,
      );
      expect(withheld.emit(root: root, fields: const {}), isEmpty);
      // Every variant local → the exhaustive matcher is emitted.
      final exhaustive = PolymorphicMatcherEmitter.withEmitter(
        ZorphyEmitter(),
        localQualNames: {
          r'alpha.dart#$Root',
          r'alpha.dart#$Local',
          r'beta.dart#$Foreign',
        },
        classIr: ir,
      );
      expect(exhaustive.emit(root: root, fields: const {}), isNotEmpty);
    });
  });
}