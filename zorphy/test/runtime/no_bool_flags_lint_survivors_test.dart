// Row 75 (specs/440): kills the survivors `lib/src/lints/no_bool_flags_lint.dart`
// reported when the file entered the sweep (#822).
//
// The lint's own suite is `test/lints/no_bool_flags_lint_test.dart`, but a
// mutant is graded by running the manifest's command, which for this scope is
// `test/runtime` only — a rule asserted somewhere the sweep never runs is a
// survivor by construction. So the branches below are pinned here, against a
// hand-built IR (the lint is pure data over `PolymorphicIr`, no build step).
//
// Measured before this file existed (`dart run mutation_test` over a one-file
// manifest: 17 mutants, 3 undetected):
//   L112 `!field.isBool || field.isDomainBool`  ->  `&&`
//   L121 `} else if (_isBehavioralFlag(...))`    ->  `} else if (!_isBehavioralFlag(...))`
//   L202 `behavioralFlags.contains(name) || prefixes`  ->  `&&`
import 'package:test/test.dart';
import 'package:zorphy/src/lints/no_bool_flags_lint.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _field(
  String name, {
  String type = 'bool',
  bool domain = false,
}) => ZorphyFieldIr(name: name, type: type, isDomainBool: domain);

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: className,
  archetype: archetype,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'discriminator',
  discriminatorValue: className.toLowerCase(),
  fields: fields,
);

ZorphyNodeIr _state(List<ZorphyFieldIr> fields) =>
    _node(r'$UiState', archetype: ArchetypeKind.state, fields: fields);

ZorphyNodeIr _intent(List<ZorphyFieldIr> fields) =>
    _node(r'$LoadIntent', archetype: ArchetypeKind.intent, fields: fields);

PolymorphicIr _ir(ZorphyNodeIr root) => PolymorphicIr(
  nodes: {root.qualifiedName: root},
  roots: [root],
  diagnostics: const [],
);

void main() {
  group('L112 — the non-boolean guard is a disjunction', () {
    test('a `String get isLoading` on a state is not a lifecycle flag', () {
      // `||` -> `&&` stops skipping non-boolean fields, so this `String`
      // would be reported for its NAME alone.
      final hits = NoBoolFlagsLint.check(
        _ir(_state([_field('isLoading', type: 'String')])),
      );

      expect(hits, isEmpty);
    });

    test('a `String get forceRefresh` on a state is not a mode switch', () {
      final hits = NoBoolFlagsLint.check(
        _ir(_state([_field('forceRefresh', type: 'String')])),
      );

      expect(hits, isEmpty);
    });

    test('an exempted domain bool is skipped even when its name matches', () {
      final hits = NoBoolFlagsLint.check(
        _ir(_state([_field('isLoading', domain: true)])),
      );

      expect(hits, isEmpty);
    });
  });

  group('L121 — only a behavioral name takes the behavioral branch', () {
    test('a plain bool on a state is not a mode switch', () {
      // `else if (!_isBehavioralFlag(...))` reports EVERY ordinary boolean,
      // so `inStock` would be read as a behavioral mode switch.
      final hits = NoBoolFlagsLint.check(
        _ir(_state([_field('inStock'), _field('enabled')])),
      );

      expect(hits, isEmpty);
    });

    test('a lifecycle name still takes the lifecycle branch', () {
      final hits = NoBoolFlagsLint.check(_ir(_state([_field('isLoading')])));

      expect(hits, hasLength(1));
      expect(hits.single.message, contains('lifecycle flag'));
    });
  });

  group('L202 — the exact set and the prefixes are alternatives', () {
    test('an exact behavioral name needs no prefix', () {
      // `||` -> `&&` leaves `silent` (an exact name, no prefix) undetected.
      final hits = NoBoolFlagsLint.check(_ir(_intent([_field('silent')])));

      expect(hits, hasLength(1));
      expect(hits.single.message, contains('behavioral mode switch'));
    });

    test('a prefixed behavioral name needs no exact match', () {
      // The other half of the same `&&`: `forceRefresh` matches by prefix.
      final hits = NoBoolFlagsLint.check(
        _ir(_intent([_field('forceRefresh')])),
      );

      expect(hits, hasLength(1));
      expect(hits.single.message, contains('behavioral mode switch'));
    });
  });
}
