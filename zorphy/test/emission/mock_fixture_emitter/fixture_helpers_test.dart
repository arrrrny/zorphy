// Paired test for lib/src/emission/mock_fixture_emitter/fixture_helpers.dart:
// `corruptMaps()` declares each `base` local only when a corruption statement
// actually references it (arrrrny/zorphy#1128).
//
// A zero-field intent used to emit `final base = validMap();` with nothing to
// corrupt. `unused_local_variable` is a warning, so a downstream
// `flutter analyze --no-fatal-infos` still exited 1 and the consumer could not
// fix generated output by hand.

@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';
import 'package:zorphy/src/emission/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _intent({
  required String className,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.intent,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: children.isEmpty,
  superTypes: const [],
  directSubTypes: children,
  allConcreteLeaves: const [],
  discriminatorKey: '',
  discriminatorValue: '',
  principalKeyFields: const [],
  replaySafe: false,
  isSyntheticLeaf: false,
  fields: fields,
);

/// The text of the `corruptMaps()` declaration in [emitted].
String _corruptMapsBody(String emitted) {
  const signature = 'List<Map<String, Object?>> corruptMaps()';
  final start = emitted.indexOf(signature);
  expect(start, isNonNegative, reason: 'no corruptMaps in:\n$emitted');
  final end = emitted.indexOf('\n  }', start);
  expect(end, isNonNegative, reason: 'unterminated corruptMaps in:\n$emitted');
  return emitted.substring(start, end);
}

void main() {
  group('WireFixtures corruptMaps()', () {
    test('a zero-field intent declares no unused base local', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _intent(className: r'$EmptyIntent'),
      );

      final body = _corruptMapsBody(emitted);
      expect(body, contains('final maps = <Map<String, Object?>>[];'));
      expect(
        body,
        isNot(contains('validMap()')),
        reason: 'nothing in a zero-field body can reference base:\n$body',
      );
    });

    test('a fielded intent still declares and uses base', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _intent(
          className: r'$NamedIntent',
          fields: const [ZorphyFieldIr(name: 'name', type: 'String')],
        ),
      );

      final body = _corruptMapsBody(emitted);
      expect(body, contains('final base = validMap();'));
      expect(body, contains('Map<String, Object?>.of(base)'));
    });

    test('a dispatch root declares no base for a leaf with nothing to '
        'corrupt', () {
      final root = _intent(
        className: r'$EmptyDispatchIntent',
        children: [
          _intent(className: r'$EmptyDispatchIntentA'),
          _intent(className: r'$EmptyDispatchIntentB'),
        ],
      );

      final body = _corruptMapsBody(MockFixtureEmitter().emitForNode(root));
      expect(body, isNot(contains('validMap(')));
      expect(body, isNot(contains('base1')));
    });

    test('an ignored field is never corrupted', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _intent(
          className: r'$IgnoredIntent',
          fields: const [
            ZorphyFieldIr(name: 'name', type: 'String'),
            ZorphyFieldIr(name: 'scratch', type: 'String?', isIgnored: true),
          ],
        ),
      );

      final body = _corruptMapsBody(emitted);
      expect(body, contains("..remove('name')"));
      expect(body, isNot(contains('scratch')));
    });

    test('a non-nullable field with a constructor default is not removed', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _intent(
          className: r'$DefaultedIntent',
          fields: const [
            ZorphyFieldIr(name: 'count', type: 'int', constructorDefault: '7'),
          ],
        ),
      );

      final body = _corruptMapsBody(emitted);
      expect(body, isNot(contains("..remove('count')")));
      expect(body, contains("['count'] = 'not-an-int'"));
    });

    test('the corruptMaps body closes with the return maps statement '
        '(typed idiom — output-identical to the raw Code)', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _intent(
          className: r'$NamedIntent',
          fields: const [ZorphyFieldIr(name: 'name', type: 'String')],
        ),
      );
      final body = _corruptMapsBody(emitted);
      expect(body, contains('return maps;'));
    });
  });
}
