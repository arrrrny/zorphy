// Mirrored asserting test for
// lib/src/emission/polymorphic_patch_emitter/wire_stage_encode.dart (AGENTS.md
// §3.9).
//
// wire_stage_encode holds the per-field toWire()/fromWire() expression arms of
// PolymorphicPatchEmitter: the enum identifier encode, the List/Set/Map
// collection arms, the DateTime/Duration/Uri/Uint8List scalar arms, the
// nullable read guard, the nullable/dynamic explicit-null clear branch, and
// the nested-node asObject read. Each assertion pins the exact emitted
// expression, so an operator/operand mutation (op.eq, and/or, arith.sub/div,
// function.arg3) changes the emitted tokens and the test fails.

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

NameTypeClassComment field(
  String name,
  String type, {
  bool isEnum = false,
  Set<String> enumElementTypes = const {},
  String? unknownEnumValue,
}) => NameTypeClassComment(
  name,
  type,
  '',
  isEnum: isEnum,
  enumElementTypes: enumElementTypes,
  unknownEnumValue: unknownEnumValue,
);

const _emitter = PolymorphicPatchEmitter(nodeTypes: {'Address'});

/// Whitespace-insensitive, token-exact containment: the builtin mutation rules
/// flip operators and swap/clear tokens, never whitespace. Formatter-only
/// wrapping (`( ` and `, )` from an 80-col reflow) is stripped so the
/// assertion stays token-exact across layouts.
String _normalize(String s) => s
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'\(\s'), '(')
    .replaceAll(RegExp(r',\s*\)'), ')');

bool has(String src, String expected) =>
    _normalize(src).contains(_normalize(expected));

String _source() => _emitter.emitStandalone(
  name: 'Doc',
  fields: [
    field('name', 'String'),
    field('opt', 'String?'),
    field('dyn', 'dynamic'),
    field('status', 'Status', isEnum: true),
    field('optStatus', 'Status?', isEnum: true),
    field('tags', 'List<Status>', enumElementTypes: {'Status'}),
    field('optTags', 'List<Status?>', enumElementTypes: {'Status'}),
    field('names', 'List<String?>'),
    field('setNames', 'Set<String>'),
    field('optSet', 'Set<Status>?', enumElementTypes: {'Status'}),
    field('counts', 'Map<String, int>'),
    field('optCounts', 'Map<String, int>?'),
    field('date', 'DateTime'),
    field('dur', 'Duration'),
    field('uri', 'Uri'),
    field('bytes', 'Uint8List'),
    field('addr', 'Address'),
  ],
);

void main() {
  final src = _source();

  group('enum encode arms', () {
    test('a top-level enum encodes its identifier behind a null guard', () {
      expect(
        has(
          src,
          "wire['status'] = this.status.valueOrNull == null "
          '? null : EnumName(this.status.valueOrNull!).name;',
        ),
        isTrue,
      );
    });

    test('a nullable collection enum null-guards the element', () {
      expect(
        has(
          src,
          '(element) => element == null ? null : EnumName(element).name',
        ),
        isTrue,
      );
    });
  });

  group('collection encode arms', () {
    test('a Set encodes as a sorted JSON List in a null-safe closure', () {
      expect(
        has(
          src,
          "wire['setNames'] = (() { final _src = "
          'this.setNames.valueOrNull?.map((element) => element); '
          'if (_src == null) return null; '
          'final _l = List<Object?>.of(_src, growable: false); '
          '_l.sort(); return _l; })();',
        ),
        isTrue,
      );
    });

    test('a Map encodes entries through MapEntry(key, value)', () {
      expect(
        has(
          src,
          "wire['counts'] = this.counts.valueOrNull?.map((key, value) => "
          'MapEntry(key, value));',
        ),
        isTrue,
      );
    });
  });

  group('scalar wire type arms', () {
    test('DateTime encodes to ISO-8601', () {
      expect(
        has(src, "wire['date'] = this.date.valueOrNull?.toIso8601String();"),
        isTrue,
      );
    });

    test('Duration encodes to microseconds', () {
      expect(
        has(src, "wire['dur'] = this.dur.valueOrNull?.inMicroseconds;"),
        isTrue,
      );
    });

    test('Uri encodes to its string form', () {
      expect(
        has(src, "wire['uri'] = this.uri.valueOrNull?.toString();"),
        isTrue,
      );
    });

    test('Uint8List encodes through base64Of', () {
      expect(
        has(
          src,
          "wire['bytes'] = ZorphyPatchWire.base64Of(this.bytes.valueOrNull);",
        ),
        isTrue,
      );
    });
  });

  group('collection decode arms', () {
    test('a Set decodes through setValue with strict duplicate detection '
        'and a set-delta map branch (#1462)', () {
      expect(
        has(
          src,
          'setNamesValue = (() { if (rawValue is List) { '
          'final decoded = ZorphyPatchWire.setValue<String>(rawValue, '
          "'\$prefix/setNames', violations, "
          'strict: mode == ZorphyWireMode.strict, '
          'decodeElement: (element, elementPath, violations) => '
          'ZorphyPatchWire.as<String>(element, elementPath, violations)); '
          'return decoded == null ? null : '
          'PatchValue<Set<String>>.set(decoded); } '
          'if (rawValue is Map) { '
          'final decoded = ZorphyPatchWire.setDelta<String>(rawValue, '
          "'\$prefix/setNames', violations, "
          '(element, elementPath, violations) => '
          'ZorphyPatchWire.as<String>(element, elementPath, violations)); '
          'return decoded == null ? null : '
          'PatchValue<Set<String>>.delta(decoded); } '
          'violations.add(FieldViolation(path: '
          "'\$prefix/setNames', "
          "expected: 'Set<Object?> or a set delta', "
          'actual: ZorphyPatchWire.describe(rawValue))); '
          'return null; })()',
        ),
        isTrue,
      );
    });

    test('a nullable Map takes the non-delta read branch', () {
      expect(
        has(
          src,
          "final optCountsDecoded = "
          "ZorphyPatchWire.mapValue<String, int>(rawValue, "
          "'\$prefix/optCounts', violations, decodeKey: (key, keyPath, "
          "violations) => ZorphyPatchWire.as<String>(key, keyPath, "
          "violations), decodeValue: (entry, entryPath, violations) => "
          "ZorphyPatchWire.as<int>(entry, entryPath, violations));",
        ),
        isTrue,
      );
    });

    test('a Map decodes through mapValue with key and value decoders', () {
      expect(
        has(
          src,
          "final decoded = ZorphyPatchWire.mapValue<String, int>(rawValue, "
          "'\$prefix/counts', violations, decodeKey: (key, keyPath, violations) "
          '=> ZorphyPatchWire.as<String>(key, keyPath, violations), '
          'decodeValue: (entry, entryPath, violations) =>',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'return decoded == null ? null : '
          'PatchValue<Map<String, int>>.set(decoded);',
        ),
        isTrue,
      );
    });
  });

  group('nullable and dynamic decode guards', () {
    test('a plain field reads without a clear branch', () {
      expect(
        has(
          src,
          "nameValue = (() { final nameDecoded = ZorphyPatchWire.as<String>("
          "rawValue, '\$prefix/name', violations); return nameDecoded == null "
          '? null : PatchValue<String>.set(nameDecoded); })();',
        ),
        isTrue,
      );
    });

    test('a nullable field emits the explicit-null clear branch', () {
      expect(
        has(
          src,
          "optValue = (() { if (rawValue == null) return "
          'PatchValue<String?>.set(null); final optDecoded = '
          "ZorphyPatchWire.as<String>(rawValue, '\$prefix/opt', violations); "
          'return optDecoded == null ? null : '
          'PatchValue<String?>.set(optDecoded); })();',
        ),
        isTrue,
      );
    });

    test('a dynamic field emits the explicit-null clear branch', () {
      expect(
        has(
          src,
          "dynValue = (() { if (rawValue == null) return "
          'PatchValue<dynamic>.set(null); final dynDecoded = '
          "ZorphyPatchWire.as<dynamic>(rawValue, '\$prefix/dyn', violations, "
          'nullable: true); return dynDecoded == null ? null : '
          'PatchValue<dynamic>.set(dynDecoded); })();',
        ),
        isTrue,
      );
    });
  });

  group('nullable element reads', () {
    test('a nullable List element guards null before the atomic read', () {
      expect(
        has(
          src,
          "namesValue = (() { final namesDecoded = "
          'ZorphyPatchWire.listValue<String?>(rawValue, '
          "'\$prefix/names', violations, (element, elementPath, violations) => "
          '(element == null ? null : ZorphyPatchWire.as<String>(element, '
          'elementPath, violations))); return namesDecoded == null ? null : '
          'PatchValue<List<String?>>.set(namesDecoded); })();',
        ),
        isTrue,
      );
    });
  });

  group('nested node reads', () {
    test('asObject is called with value, path, violations in order', () {
      expect(
        has(
          src,
          "final map = ZorphyPatchWire.asObject(rawValue, '\$prefix/addr', "
          'violations);',
        ),
        isTrue,
      );
    });

    test('a null object read short-circuits before fromWire', () {
      expect(
        has(
          src,
          'return map == null ? null : Address.fromWire(map, '
          'mode: mode, maxDepth: maxDepth, depth: (depth) + 1)'
          '.fold<Address?>((decoded) => decoded, (error) {',
        ),
        isTrue,
      );
    });
  });

  group('enum fallback identity matching (#1451)', () {
    test('a prefixed enum field receives its qualified fallback', () {
      final prefixed = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field(
            'tier',
            'p.Tier',
            isEnum: true,
            unknownEnumValue: 'p.Tier.unknown',
          ),
        ],
      );
      expect(
        has(
          prefixed,
          'ZorphyPatchWire.enumByName<p.Tier>(p.Tier.values, rawValue, '
          "'\$prefix/tier', violations, unknownValue: p.Tier.unknown, "
          'mode: mode)',
        ),
        isTrue,
      );
    });

    test(
      'a Map of a local and a prefixed same-named enum sends the fallback only '
      'to the prefixed enum',
      () {
        final mapped = _emitter.emitStandalone(
          name: 'Doc',
          fields: [
            field(
              'tiers',
              'Map<Tier, p.Tier>',
              enumElementTypes: {'Tier', 'p.Tier'},
              unknownEnumValue: 'p.Tier.unknown',
            ),
          ],
        );
        final normalized = _normalize(mapped);
        expect(
          normalized.contains(
            'ZorphyPatchWire.enumByName<Tier>(Tier.values, key, keyPath, '
            'violations, mode: mode)',
          ),
          isTrue,
          reason: 'the local Tier key must not receive the p.Tier fallback',
        );
        expect(
          normalized.contains(
            'ZorphyPatchWire.enumByName<p.Tier>(p.Tier.values, entry, '
            'entryPath, violations, unknownValue: p.Tier.unknown, mode: mode)',
          ),
          isTrue,
        );
      },
    );
  });
}
