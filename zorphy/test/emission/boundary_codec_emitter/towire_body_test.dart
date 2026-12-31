// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/towire_body.dart:
// `includeIfNull` controls explicit-null keys on toWire (issue #1275), the
// maxDepth guard, the hierarchy discriminator stamp, the schemaVersion
// envelope, and the public wireExpression nullable IIFE.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _root() => ZorphyNodeIr(
  className: r'$Root',
  cleanName: 'Root',
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: false,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'root',
  principalKeyFields: const [],
);

ZorphyNodeIr _nodeV({
  int schemaVersion = 1,
  List<ZorphyNodeIr> superTypes = const [],
  String discriminatorKey = 'kind',
  String discriminatorValue = 'record',
}) => ZorphyNodeIr(
  className: r'$Record',
  cleanName: 'Record',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: superTypes,
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: discriminatorKey,
  discriminatorValue: discriminatorValue,
  principalKeyFields: const [],
  schemaVersion: schemaVersion,
);

ZorphyNodeIr _node() => _nodeV();

String _emitNode(
  ZorphyNodeIr node,
  Map<String, List<BoundaryField>> fields, {
  BoundaryCodecEmitter emitter = const BoundaryCodecEmitter(),
}) => ZorphyEmitter().emitSpecs([
  emitter.toWire(node, fields, maxDepth: emitter.maxDepth),
]);

String _emit(List<BoundaryField> fields) =>
    _emitNode(_node(), {r'$Record': fields});

void main() {
  test(
    'includeIfNull: false omits a null key even with a constructor default',
    () {
      final code = _emit(const [
        BoundaryField(
          name: 'note',
          type: 'String?',
          defaultValue: "'default'",
          includeIfNull: false,
        ),
      ]);
      expect(code, contains('if (_note != null)'));
      expect(code, isNot(contains("map['note'] = _note == null ? null")));
    },
  );

  test('includeIfNull: true writes an explicit null key', () {
    final code = _emit(const [
      BoundaryField(name: 'note', type: 'String?', includeIfNull: true),
    ]);
    expect(code, contains("map['note'] = _note == null ? null"));
  });

  test('with no override a defaulted nullable field writes its null', () {
    final code = _emit(const [
      BoundaryField(name: 'note', type: 'String?', defaultValue: "'default'"),
    ]);
    expect(code, contains("map['note'] = _note == null ? null"));
  });

  test(
    'a bounded emitter emits the maxDepth guard; an unbounded one omits it',
    () {
      final fields = {
        r'$Record': const [BoundaryField(name: 'a', type: 'String')],
      };
      final bounded = _emitNode(
        _node(),
        fields,
        emitter: const BoundaryCodecEmitter(maxDepth: 8),
      );
      // The configured bound is forwarded into the emitted signature, so the
      // body guard reads a declared parameter carrying that bound.
      expect(bounded, contains('int maxDepth = 8'));
      expect(bounded, contains('if (depth > maxDepth)'));
      expect(bounded, contains('max_depth_exceeded'));
      final unbounded = _emitNode(_node(), fields);
      expect(unbounded, isNot(contains('int maxDepth')));
      expect(unbounded, isNot(contains('if (depth > maxDepth)')));
    },
  );

  test('a leaf that sits in a hierarchy stamps its discriminator tag', () {
    // A leaf WITH superTypes stamps its key/value; the standalone leaf above
    // does not. Inverting the superTypes check would drop the stamp here.
    final code = _emitNode(_nodeV(superTypes: [_root()]), {
      r'$Record': const [BoundaryField(name: 'a', type: 'String')],
    });
    expect(code, contains("{'kind': 'record'}"));
    // A standalone leaf (no superTypes) omits the stamp: inverting the
    // superTypes check would stamp it here too, so the negative pins it.
    final standalone = _emit(const [BoundaryField(name: 'a', type: 'String')]);
    expect(standalone, isNot(contains("{'kind': 'record'}")));
  });

  test('schemaVersion > 1 with no declared field writes the envelope', () {
    final code = _emitNode(_nodeV(schemaVersion: 2), {
      r'$Record': const [BoundaryField(name: 'a', type: 'String')],
    });
    expect(code, contains("map['schemaVersion'] = 2;"));
  });

  test('a declared schemaVersion field suppresses the envelope (#1692)', () {
    // The declared field owns the reserved wire key, so the envelope line is
    // not emitted even at schemaVersion > 1 — the declared-field guard the
    // typed envelope emission reads.
    final code = _emitNode(_nodeV(schemaVersion: 2), {
      r'$Record': const [
        BoundaryField(name: 'schemaVersion', type: 'int'),
        BoundaryField(name: 'a', type: 'String'),
      ],
    });
    expect(code, isNot(contains("map['schemaVersion'] = 2;")));
  });

  test('schemaVersion == 1 writes no envelope', () {
    final code = _emitNode(_nodeV(schemaVersion: 1), {
      r'$Record': const [BoundaryField(name: 'a', type: 'String')],
    });
    expect(code, isNot(contains("map['schemaVersion']")));
  });

  test(
    'a declared schemaVersion field owns the key and is not overwritten',
    () {
      final code = _emitNode(_nodeV(schemaVersion: 2), {
        r'$Record': const [BoundaryField(name: 'schemaVersion', type: 'int')],
      });
      // The field owns the key, so the envelope must not clobber it.
      expect(code, contains("map['schemaVersion'] = this.schemaVersion;"));
      expect(code, isNot(contains("map['schemaVersion'] = 2;")));
    },
  );

  test('the public wireExpression IIFEs a nullable field and leaves a non-nullable bare', () {
    const emitter = BoundaryCodecEmitter();
    final nullable = emitter.wireExpression(
      const BoundaryField(name: 'note', type: 'String?'),
    );
    expect(nullable, contains('final _note = this.note'));
    expect(nullable, contains('_note == null ? null'));
    final plain = emitter.wireExpression(
      const BoundaryField(name: 'count', type: 'int'),
    );
    expect(plain, isNot(contains('(() { final _count')));
    expect(plain, contains('count'));
  });

  test(
    'a \$-bearing discriminator stamp is escaped in the hierarchy (#534)',
    () {
      final code = _emitNode(
        _nodeV(
          superTypes: [_root()],
          discriminatorKey: r'k$nd',
          discriminatorValue: r'v$lue',
        ),
        {
          r'$Record': const [BoundaryField(name: 'a', type: 'String')],
        },
      );
      expect(code, contains(r"{'k\$nd': 'v\$lue'}"));
      expect(code, isNot(contains(r"{'k$nd': 'v$lue'}")));
    },
  );
}
