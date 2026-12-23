// Fast runtime coverage for the intent constructor's collection snapshot
// (arrrrny/zorphy#1280).
//
// The mutation sweep grades `lib/src/emission/intent_emitter/class_members.dart`
// through `test/runtime`, cheapest suite first. The analyzer-backed evaluated
// suite carries the end-to-end proof, but it is tagged `analyzer` and only runs
// for the survivors of the cheap leg, so the copy-vs-alias decision is pinned
// here against a hand-built IR that needs no analyzer:
//
//   * a declared `List`/`Set`/`Map` field is taken as a plain parameter and
//     snapshotted into an unmodifiable copy in the initializer list, so a
//     caller that keeps the collection cannot re-key a constructed intent;
//   * a nullable collection keeps an explicit `null`;
//   * a scalar keeps its field formal.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/intent_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf(List<ZorphyFieldIr> fields) => ZorphyNodeIr(
  className: r'$ScrapePageIntent',
  cleanName: 'ScrapePageIntent',
  qualifiedName: 'lib#ScrapePageIntent',
  archetype: ArchetypeKind.intent,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'scrape_page_intent',
  replaySafe: false,
  intentName: 'ScrapePage',
  fields: fields,
);

String _emit(List<ZorphyFieldIr> fields) {
  final node = _leaf(fields);
  final ir = PolymorphicIr(
    nodes: {node.qualifiedName: node},
    roots: [node],
    diagnostics: const [],
  );
  return IntentEmitter().emitIntents(ir).replaceAll(RegExp(r'\s+'), ' ');
}

void main() {
  test('a collection field is snapshot, a scalar keeps its field formal', () {
    final out = _emit(const [
      ZorphyFieldIr(name: 'target', type: 'Map<String, Object?>'),
      ZorphyFieldIr(name: 'refreshKey', type: 'String'),
      ZorphyFieldIr(name: 'slots', type: 'Map<String, String>'),
      ZorphyFieldIr(name: 'tags', type: 'List<String>', isNullable: true),
      // A generic that is NOT a collection: its `>` alone must not make a
      // `List`/`Set`/`Map` branch match.
      ZorphyFieldIr(name: 'patch', type: 'ZorphyPatch<Product>'),
    ]);

    expect(out, contains('required Map<String, Object?> target'));
    expect(out, contains('target = Map<String, Object?>.unmodifiable(target)'));
    expect(out, contains('slots = Map<String, String>.unmodifiable(slots)'));
    expect(
      out,
      contains('tags = tags == null ? null : List<String>.unmodifiable(tags)'),
    );
    expect(out, contains('required this.refreshKey'));
    expect(out, isNot(contains('required this.target')));
    expect(out, contains('required this.patch'));
    expect(out, isNot(contains('unmodifiable(patch)')));
  });

  test('a Set field is snapshot too', () {
    final out = _emit(const [
      ZorphyFieldIr(name: 'labels', type: 'Set<String>'),
    ]);

    expect(out, contains('required Set<String> labels'));
    expect(out, contains('labels = Set<String>.unmodifiable(labels)'));
  });

  test('a collection type parameter is left alone', () {
    // `T` is opaque: it MAY hold a collection at runtime, but no snapshot
    // constructor can be named for it, so it keeps the field formal exactly
    // as the other archetypes do.
    final out = _emit(const [ZorphyFieldIr(name: 'value', type: 'T')]);

    expect(out, contains('required this.value'));
  });
}
