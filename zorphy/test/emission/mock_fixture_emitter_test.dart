// Paired test for lib/src/emission/mock_fixture_emitter.dart: the collection
// seed branches must forward the depth expression the caller supplied.
//
// A `samplePatch()` has no `depth` parameter of its own (the emitter passes
// the literal `1`), so any branch that drops the expression emits
// `depth + 1` into a method where `depth` is unbound and the generated
// library stops compiling. The Set fallback was the one branch that dropped
// it (arrrrny/zorphy#1076).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  bool isSealedRoot = false,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  String? principalKey,
  String discriminatorValue = '',
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.entity,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: superTypes.isNotEmpty && children.isNotEmpty,
  isConcreteLeaf: children.isEmpty,
  superTypes: superTypes,
  directSubTypes: children,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: discriminatorValue,
  principalKeyFields: principalKey == null
      ? const []
      : List<String>.unmodifiable([principalKey]),
  replaySafe: null,
  isSyntheticLeaf: false,
  fields: fields,
);

/// The substring of [out] between [from] and the first [to] after it.
String _slice(String out, String from, String to) {
  final start = out.indexOf(from);
  expect(start, isNot(-1), reason: 'missing "$from" in:\n$out');
  final end = out.indexOf(to, start + from.length);
  expect(end, isNot(-1), reason: 'missing "$to" after "$from" in:\n$out');
  return out.substring(start, end);
}

void main() {
  group('collection seeds forward the depth expression', () {
    /// A single leaf entity with one field per collection shape that recurses
    /// into a known contract's `MockData`.
    ZorphyNodeIr parent() => _node(
      className: r'$Parent',
      isSealedRoot: true,
      principalKey: 'id',
      fields: const [
        ZorphyFieldIr(name: 'id', type: 'String'),
        ZorphyFieldIr(name: 'fromList', type: r'List<List<Child>>'),
        ZorphyFieldIr(name: 'fromSet', type: r'Set<List<Child>>'),
        ZorphyFieldIr(name: 'fromMap', type: r'Map<String, List<Child>>'),
      ],
    );

    late String out;

    setUpAll(() {
      // `$Child` is a sibling root's node in a real composition; naming it as
      // a known contract is what makes the nested seed resolvable here.
      out = MockFixtureEmitter().emit(parent(), knownContracts: {'Child'});
    });

    test('samplePatch has no depth parameter, so no branch names depth + 1', () {
      final patch = _slice(out, 'samplePatch()', 'return patch;');
      expect(
        patch,
        isNot(contains('depth + 1')),
        reason:
            'samplePatch() is emitted with the literal depth 1; a branch that '
            'drops the expression emits an unbound `depth`:\n$patch',
      );
      expect(patch, contains('depth: 1'));
    });

    /// The emitted `patch = patch.with<Name>(…);` statement, whitespace
    /// collapsed so a multi-line literal matches a one-line pattern.
    String statement(String name) {
      final flat = _slice(
        out,
        'samplePatch()',
        'return patch;',
      ).replaceAll(RegExp(r'\s+'), ' ');
      final start = flat.indexOf('with$name(');
      expect(start, isNot(-1), reason: 'no with$name in:\n$flat');
      final end = flat.indexOf(');', start);
      return flat.substring(start, end);
    }

    test('the List branch keeps the literal depth', () {
      final stmt = statement('FromList');
      expect(stmt, contains('depth: 1'));
      expect(stmt, isNot(contains('depth + 1')));
    });

    test('the Set branch keeps the literal depth', () {
      final stmt = statement('FromSet');
      expect(stmt, contains('depth: 1'));
      expect(stmt, isNot(contains('depth + 1')));
    });

    test('the Map branch keeps the literal depth', () {
      final stmt = statement('FromMap');
      expect(stmt, contains('depth: 1'));
      expect(stmt, isNot(contains('depth + 1')));
    });
  });
}
