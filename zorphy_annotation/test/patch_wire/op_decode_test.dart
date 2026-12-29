// Paired test for zorphy_annotation/lib/src/patch_wire/op_decode.dart.
//
// Issue #1445:
//   - AC1: ZorphyPatchWire.mapDelta must decode the wrapped
//     `{"ops": [...]}` envelope (what MapPatchDelta.toWire emits) to its ops,
//     not read the whole map as one replacement key 'ops'.
//   - AC5: _listDelta must validate an upsert index against the known length
//     (it passed null, so index 999 on a length-2 list decoded cleanly).
//
// Before the fix these fail (RED) for the reasons the issue names.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

int? _int(Object? value, String path, List<FieldViolation> v) =>
    ZorphyPatchWire.as<int>(value, path, v);

void main() {
  group('AC1 mapDelta decodes the wrapped {"ops": [...]} envelope', () {
    test('a MapPatchDelta.toWire() round-trips through mapDelta intact', () {
      final original = MapPatchDelta<String, int>(<MapPatchOp<String, int>>[
        MapPatchOp<String, int>.put('a', 1),
        MapPatchOp<String, int>.remove('b'),
      ]);
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.mapDelta<String, int>(
        original.toWire(), // {'ops': [put a, remove b]}
        '/m',
        violations,
        decodeKey: ZorphyPatchWire.stringKey,
        decodeValue: _int,
      );

      expect(violations, isEmpty);
      expect(decoded, isNotNull);
      // The whole map must NOT collapse to a single 'ops' replacement key.
      expect(decoded!.ops, hasLength(2));
      expect(decoded.apply(<String, int>{'b': 0, 'c': 2}), {'a': 1, 'c': 2});
    });

    test('an explicit {"ops": [...]} envelope decodes to its ops', () {
      final envelope = <String, Object?>{
        'ops': [
          {'op': 'put', 'key': 'a', 'value': 1},
          {'op': 'remove', 'key': 'b'},
        ],
      };
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.mapDelta<String, int>(
        envelope,
        '/m',
        violations,
        decodeKey: ZorphyPatchWire.stringKey,
        decodeValue: _int,
      );

      expect(violations, isEmpty);
      expect(delta, isNotNull);
      expect(delta!.apply(<String, int>{'b': 0}), {'a': 1});
    });
  });

  group('AC5 _listDelta validates the upsert index against knownLength', () {
    test('an upsert index beyond knownLength is a violation', () {
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.listDelta<int>(
        {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [10, 20],
            }, // knownLength = 2
            {
              'op': 'upsert',
              'index': 5,
              'value': 99,
            }, // 5 > 2: must be rejected
          ],
        },
        '/list',
        violations,
        _int,
      );

      expect(delta, isNull);
      expect(violations, isNotEmpty);
      expect(
        violations.any(
          (v) => v.path.contains('/upsert') || v.path.contains('/index'),
        ),
        isTrue,
      );
    });

    test('an upsert index == knownLength appends and stays valid', () {
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.listDelta<int>(
        {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [10, 20],
            }, // knownLength = 2
            {'op': 'upsert', 'index': 2, 'value': 99}, // == 2: appends
          ],
        },
        '/list',
        violations,
        _int,
      );

      expect(violations, isEmpty);
      expect(delta, isNotNull);
      expect(delta!.apply(<int>[]), <int>[10, 20, 99]);
    });

    test('an upsert index below knownLength replaces and stays valid', () {
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.listDelta<int>(
        {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [10, 20],
            }, // knownLength = 2
            {'op': 'upsert', 'index': 0, 'value': 99}, // < 2: replaces
          ],
        },
        '/list',
        violations,
        _int,
      );

      expect(violations, isEmpty);
      expect(delta, isNotNull);
      expect(delta!.apply(<int>[]), <int>[99, 20]);
    });
  });
}
