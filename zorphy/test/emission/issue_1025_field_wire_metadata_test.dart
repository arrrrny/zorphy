// Emitter coverage for the first-party field wire metadata (zorphy#1025):
// `@ZorphyField(wireName:)` renames the wire key on both directions, and
// `@ZorphyField(ignore: true)` keeps the constructor field while excluding it
// from the wire surface.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node() => ZorphyNodeIr(
  className: r'$Record',
  cleanName: 'Record',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'Record',
  replaySafe: null,
  isSyntheticLeaf: false,
);

String _compact(String source) => source.replaceAll(RegExp(r'\s+'), '');

void main() {
  late String codec;

  setUp(() {
    final methods = const BoundaryCodecEmitter().emitCodec(_node(), {
      r'$Record': const [
        BoundaryField(name: 'internalId', type: 'String', wireName: 'id'),
        BoundaryField(
          name: 'cache',
          type: 'String',
          ignore: true,
          defaultValue: "'none'",
        ),
      ],
    });
    codec = _compact(ZorphyEmitter().emitSpecs(methods));
  });

  test('fromWire reads the declared wire key, not the Dart name', () {
    expect(codec, contains("rawMap['id']"));
    expect(codec, isNot(contains("rawMap['internalId']")));
  });

  test('toWire writes the declared wire key, not the Dart name', () {
    expect(codec, contains("map['id']=this.internalId;"));
    expect(codec, isNot(contains("map['internalId']")));
  });

  test('an ignored field is never written nor read off the wire', () {
    expect(codec, isNot(contains("map['cache']")));
    expect(codec, isNot(contains("rawMap['cache']")));
    // It is still constructed, from its declared default.
    expect(codec, contains('cache:_zorphyDefault_cache()'));
  });
}
