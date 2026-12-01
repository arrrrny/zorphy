// Specs/440 row 41 — survivor-killing supplement for `mock_fixture_emitter.dart`.
//
// The golden suite (`mock_data_golden_test.dart`) pins the happy paths; this
// file pins the seed-expression and type-classification branches that sweep 1
// left alive: exact per-type seed arithmetic, the unparseable-wrapper and
// uncloseable-bracket arms of `_structuredSeed`, every `_corruptValueForType`
// branch, the preset/example fit-fallthroughs of `_seedValue`, the intent vs
// entity construction split, and the `uuidSeed` / `slug` public surface.

import 'package:test/test.dart';
import 'package:zorphy/src/emitters/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

ZorphyNodeIr _node({
  required String className,
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool isSealedRoot = false,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  String? principalKey,
  String discriminatorValue = '',
  List<ZorphyFieldIr> fields = const [],
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: archetype,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: superTypes.isNotEmpty && children.isNotEmpty,
  isConcreteLeaf: children.isEmpty,
  superTypes: superTypes,
  directSubTypes: children,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: discriminatorValue,
  principalKey: principalKey,
  replaySafe: archetype == ArchetypeKind.intent ? false : null,
  isSyntheticLeaf: false,
  fields: fields,
  typeParameters: typeParameters,
);

ZorphyFieldIr _f(
  String name,
  String type, {
  bool nullable = false,
  bool isEnum = false,
  List<String> enumValues = const [],
}) => ZorphyFieldIr(
  name: name,
  type: type,
  isNullable: nullable,
  isEnum: isEnum,
  enumValues: enumValues,
);

/// Independent re-derivation of the emitter's stable per-field offset: the
/// assertion must not reuse the implementation it checks.
int _stable(String fieldName) {
  var sum = 0;
  for (var i = 0; i < fieldName.length; i++) {
    sum = (sum * 31 + fieldName.codeUnitAt(i)) % 1000;
  }
  return sum;
}

final _emitter = MockFixtureEmitter();

void main() {
  group('scalar default seeds (exact arithmetic)', () {
    final out = _emitter.emitForNode(
      _node(
        className: r'$Probe',
        fields: [
          _f('alpha', 'int'),
          _f('beta', 'num'),
          _f('gamma', 'double'),
          _f('delta', 'bool'),
          _f('zeta', 'DateTime'),
          _f('eta', 'Duration'),
          _f('label', 'String'),
        ],
      ),
    );

    test('int and num seed as `seed % 97 + offset`', () {
      expect(out, contains('alpha: seed % 97 + ${_stable('alpha')}'));
      expect(out, contains('beta: seed % 97 + ${_stable('beta')}'));
    });

    test('double seeds with the .toDouble() - 0.5 tail', () {
      expect(
        out,
        contains('gamma: (seed % 97 + ${_stable('gamma')}).toDouble() - 0.5'),
      );
    });

    test('bool seeds as an even-parity test', () {
      expect(out, contains('delta: (seed + ${_stable('delta')}) % 2 == 0'));
      expect(out, isNot(contains('% 2 != 0')));
    });

    test('DateTime anchors on utc(2026, 1, 1) plus the offset hours', () {
      expect(out, contains('DateTime.utc(2026, 1, 1)'));
      expect(out, contains('Duration(hours: seed + ${_stable('zeta')})'));
    });

    test('Duration seeds hours from seed plus offset', () {
      expect(out, contains('eta: Duration(hours: seed + ${_stable('eta')})'));
    });

    test('String seeds as the interpolated slug', () {
      expect(out, contains("label: 'label-\${seed}'"));
    });

    test('Duration and bare custom names take no corrupt literal', () {
      // `eta` is a Duration and `Foo` is unrecognized: the corrupt zoo skips
      // both, so a wrong-type map cannot leak in for them.
      expect(out, isNot(contains("['eta'] =")));
    });
  });

  group('structured default seeds', () {
    final seedable = _emitter.emitForNode(
      _node(
        className: r'$S8',
        fields: [
          _f('xs', 'List<String>'),
          _f('s1', 'Set<String>'),
          _f('m1', 'Map<String,int>'),
          _f('m2', 'Map<String,Foo>'),
          _f('m3', 'Map<Foo,String>'),
        ],
      ),
    );

    test('List/Set seed one element of the element type', () {
      expect(seedable, contains("xs: ['xs-\${seed}']"));
      expect(seedable, contains("s1: {'s1-\${seed}'}"));
    });

    test('Map seeds one entry with typed key and value', () {
      expect(
        seedable,
        contains("m1: {'m1-\${seed}': seed % 97 + ${_stable('m1')}}"),
      );
    });

    test('unseedable element/value/key fall back to empty collections', () {
      expect(seedable, contains('m2: {}'));
      expect(seedable, contains('m3: {}'));
      expect(seedable, isNot(contains('UnsupportedError')));
    });

    final nested = _emitter.emitForNode(
      _node(
        className: r'$S4',
        fields: [_f('deep', 'Map<String,Map<String,int>>')],
      ),
    );

    test('the top-level comma split survives nested generics', () {
      expect(
        nested,
        contains(
          "'deep-\${seed}': {'deep-\${seed}': "
          'seed % 97 + ${_stable('deep')}}',
        ),
      );
    });

    final uncloseable = _emitter.emitForNode(
      _node(
        className: r'$S3',
        fields: [
          _f('a1', 'List<String', nullable: true),
          _f('a2', 'Set<String', nullable: true),
          _f('a3', 'Map<String,int', nullable: true),
          _f('a4', 'List<String>', nullable: true),
        ],
      ),
    );

    test('unclosed brackets leave the field unseeded, not empty', () {
      expect(uncloseable, isNot(contains('a1:')));
      expect(uncloseable, isNot(contains('a2:')));
      expect(uncloseable, isNot(contains('a3:')));
      expect(uncloseable, contains("a4: ['a4-\${seed}']"));
    });

    final qrx = _emitter.emitForNode(
      _node(className: r'$S1', fields: [_f('xs', 'Qrx<String>')]),
    );
    final mapx = _emitter.emitForNode(
      _node(className: r'$S2', fields: [_f('mk', 'Mapx<String,int>')]),
    );

    test('a bracketed wrapper that is not a known kind blocks the node', () {
      expect(
        qrx,
        contains(
          'S1MockData has no seedable value: xs is Qrx<String>, '
          'which this emitter cannot seed',
        ),
      );
      expect(
        mapx,
        contains(
          'S2MockData has no seedable value: mk is Mapx<String,int>, '
          'which this emitter cannot seed',
        ),
      );
    });

    final broken = _emitter.emitForNode(
      _node(className: r'$SB', fields: [_f('mp', 'Map<String>')]),
    );

    test('a comma-less Map<String> blocks instead of crashing', () {
      expect(
        broken,
        contains(
          'SBMockData has no seedable value: mp is Map<String>, '
          'which this emitter cannot seed',
        ),
      );
    });
  });

  group('hint precedence (_seedValue)', () {
    final hints = _emitter.emitForNode(
      _node(
        className: r'$Hinty',
        fields: [
          _f('mail', 'String'),
          _f('uid', 'String'),
          _f('link', 'String'),
          _f('total', 'num'),
          _f('cents', 'int'),
          _f('bad', 'int'),
          _f('opt', 'String?', nullable: true),
          _f('attrs', 'Map<String,int>'),
          _f('wrong', 'Map<String,int>'),
        ],
      ),
      mockSeeds: {
        'mail': ZorphyMock(preset: ZorphyMockPresets.email),
        'uid': ZorphyMock(preset: ZorphyMockPresets.uuid),
        'link': ZorphyMock(preset: ZorphyMockPresets.url),
        'total': ZorphyMock(preset: ZorphyMockPresets.price),
        'cents': ZorphyMock(preset: ZorphyMockPresets.price),
        'bad': ZorphyMock(example: 'oops'),
        'opt': ZorphyMock(preset: ZorphyMockPresets.email),
        'attrs': ZorphyMock(example: {'a': 1}),
        'wrong': ZorphyMock(example: {'a': 'nope'}),
      },
    );

    test('fitting presets render their canonical literals', () {
      expect(hints, contains("mail: 'mail@example.com'"));
      expect(hints, contains("uid: '0a6b0f25-215e-4909-81e9-215e90900a6b'"));
      expect(hints, contains("link: 'https://example.com/link'"));
      expect(hints, contains('total: 19.99'));
    });

    test(
      'a preset on a null-example hint still applies to a nullable field',
      () {
        expect(hints, contains("opt: 'opt@example.com'"));
      },
    );

    test('price on an int field falls through to the type default', () {
      expect(hints, contains('cents: seed % 97 + ${_stable('cents')}'));
      expect(hints, isNot(contains('19.99, ')));
    });

    test('a wrong-kind example falls through to the type default', () {
      expect(hints, contains('bad: seed % 97 + ${_stable('bad')}'));
      expect(hints, isNot(contains("'oops'")));
    });

    test('a map example is checked key AND value before fitting', () {
      expect(hints, contains("attrs: {'a': 1}"));
      expect(
        hints,
        contains("wrong: {'wrong-\${seed}': seed % 97 + ${_stable('wrong')}}"),
      );
      expect(hints, isNot(contains("'nope'")));
    });
  });

  group('example fit rules (_exampleFitsType)', () {
    final fits = _emitter.emitForNode(
      _node(
        className: r'$S5',
        fields: [
          _f('n7', 'num'),
          _f('d8', 'double'),
          _f('str', 'String?', nullable: true),
          _f('mp5', 'Map<,String>', nullable: true),
          _f('mp4', 'Map<String>', nullable: true),
          _f('plain', 'String', enumValues: ['x']),
        ],
      ),
      mockSeeds: {
        'n7': ZorphyMock(example: 7),
        'd8': ZorphyMock(example: 1.5),
        'str': ZorphyMock(example: 'keep'),
        'mp5': ZorphyMock(example: <String, int>{}),
        'mp4': ZorphyMock(example: {'x': 1}),
      },
    );

    test('num/double accept numeric examples', () {
      expect(fits, contains('n7: 7'));
      expect(fits, contains('d8: 1.5'));
    });

    test('the outer ? is stripped before the kind check', () {
      expect(fits, contains("str: 'keep'"));
    });

    test('malformed Map argument lists never fit an example', () {
      expect(fits, isNot(contains('mp5:')));
      expect(fits, isNot(contains('mp4:')));
    });

    test('enumValues on a non-enum field do not trigger the index seed', () {
      expect(fits, contains("plain: 'plain-\${seed}'"));
      expect(fits, isNot(contains('.values[')));
    });
  });

  group('enum index seed', () {
    test('an enum with members seeds via values[seed % length]', () {
      final out = _emitter.emitForNode(
        _node(
          className: r'$Tiers',
          fields: [
            _f('tier', 'Tier', isEnum: true, enumValues: ['a', 'b']),
          ],
        ),
      );
      expect(out, contains('tier: Tier.values[seed % Tier.values.length]'));
    });

    test('an enum without members stays unseedable', () {
      final out = _emitter.emitForNode(
        _node(
          className: r'$Tiers2',
          fields: [_f('tier', 'Tier2', isEnum: true)],
        ),
      );
      expect(
        out,
        contains(
          'Tiers2MockData has no seedable value: tier is Tier2, '
          'which this emitter cannot seed',
        ),
      );
    });
  });

  group('construction split and wire gating', () {
    test('an intent leaf with no payload builds without const', () {
      final out = _emitter.emitForNode(
        _node(className: r'$Ping', archetype: ArchetypeKind.intent),
      );
      expect(out, contains('return Ping();'));
      expect(out, isNot(contains('const Ping()')));
    });

    test('an entity leaf with no payload builds const', () {
      final out = _emitter.emitForNode(_node(className: r'$S7'));
      expect(out, contains('return const S7();'));
    });

    test('an intent constructs through its named constructor', () {
      final out = _emitter.emitForNode(
        _node(
          className: r'$Pong',
          archetype: ArchetypeKind.intent,
          fields: [_f('note', 'String')],
        ),
      );
      expect(out, contains("return Pong(note: 'note-\${seed}');"));
      expect(out, isNot(contains('Pong.fromTrusted')));
    });

    test('an entity constructs through fromTrusted', () {
      final out = _emitter.emitForNode(
        _node(className: r'$V', fields: [_f('note', 'String')]),
      );
      expect(out, contains("V.fromTrusted(note: 'note-\${seed}')"));
    });

    test('WireFixtures emit for entity and intent but not for value', () {
      final value = _emitter.emitForNode(
        _node(
          className: r'$Point',
          archetype: ArchetypeKind.value,
          fields: [_f('x', 'int')],
        ),
      );
      expect(
        value,
        contains('Point.fromTrusted(x: seed % 97 + ${_stable('x')})'),
      );
      expect(value, isNot(contains('WireFixtures')));
      final intent = _emitter.emitForNode(
        _node(className: r'$Ping2', archetype: ArchetypeKind.intent),
      );
      expect(intent, contains('Ping2WireFixtures'));
    });

    test('a non-leaf whose only leaf is generic refuses to seed', () {
      final generic = _node(
        className: r'$GenLeaf',
        typeParameters: ['T'],
        fields: [_f('x', 'T')],
      );
      final out = _emitter.emitForNode(
        _node(className: r'$Rooted', isSealedRoot: true, children: [generic]),
      );
      expect(
        out,
        contains(
          'RootedMockData has no seedable value: no concrete subtype is '
          'emittable (a generic subtype is skipped)',
        ),
      );
    });
  });

  group('corruptMaps zoo', () {
    final zoo = [
      _f('rs', 'String'),
      _f('ns', 'String?', nullable: true),
      _f('i', 'int'),
      _f('d', 'double'),
      _f('n', 'num'),
      _f('b', 'bool'),
      _f('dt', 'DateTime'),
      _f('ls', 'List<String>'),
      _f('si', 'Set<int>'),
      _f('mp', 'Map<String,int>'),
      _f('obj', 'Object'),
      _f('foo', 'Foo'),
    ];
    late final String out;

    setUpAll(() {
      final root = _node(
        className: r'$ZooRoot',
        isSealedRoot: true,
        principalKey: 'rs',
        children: [
          _node(
            className: r'$ZooA',
            principalKey: 'rs',
            superTypes: [_node(className: r'$ZooRoot', isSealedRoot: true)],
            fields: zoo,
          ),
          _node(
            className: r'$ZooB',
            principalKey: 'rs',
            superTypes: [_node(className: r'$ZooRoot', isSealedRoot: true)],
            fields: zoo,
          ),
        ],
        fields: zoo,
      );
      out = _emitter.emitForNode(root);
    });

    test('a base is emitted per rotation arm', () {
      expect(out, contains('final base = validMap();'));
      expect(out, contains('final base1 = validMap(seed: 1);'));
      expect(out, contains('Map<String, Object?>.of(base1)..remove(\'rs\')'));
    });

    test('the discriminator is corrupted only as missing and unknown', () {
      expect(out, contains("..remove('kind')"));
      expect(out, contains("'__unknown_discriminator__'"));
    });

    test('required fields lose their key; nullable ones do not', () {
      expect(out, contains("..remove('rs')"));
      expect(out, isNot(contains("..remove('ns')")));
    });

    test('every declared type maps to its honest wrong-type literal', () {
      expect(out, contains("['rs'] = 12345"));
      expect(out, contains("['ns'] = 12345"));
      expect(out, contains("['i'] = 'not-an-int'"));
      expect(out, contains("['d'] = 'not-a-number'"));
      expect(out, contains("['n'] = 'not-a-number'"));
      expect(out, contains("['b'] = 'not-a-bool'"));
      expect(out, contains("['dt'] = 'not-a-datetime'"));
      expect(out, contains("['ls'] = 'not-a-list'"));
      expect(out, contains("['si'] = 'not-a-list'"));
      expect(out, contains("['mp'] = 'not-a-map'"));
    });

    test('unclassifiable types get no fabricated corruption', () {
      expect(out, isNot(contains("['obj'] =")));
      expect(out, isNot(contains("['foo'] =")));
    });
  });

  group('public name helpers', () {
    test('slug lowercases word chars and dashes everything else', () {
      expect(MockFixtureEmitter.slug('a+b'), 'a-b');
      expect(MockFixtureEmitter.slug('12+'), '12-');
      expect(MockFixtureEmitter.slug('_name'), 'name');
      expect(MockFixtureEmitter.slug('A Z'), 'a-z');
    });

    test('uuidSeed is deterministic and shaped like a UUID', () {
      expect(uuidSeed('uid', 0), '0a6b0f25-215e-4909-81e9-215e90900a6b');
      expect(uuidSeed('id', 7), '1f77d6c5-49df-4398-81f3-49df39801f77');
      expect(uuidSeed('a', 0), '661a6519-0463-4c3f-823c-0463c3f9661a');
      expect(uuidSeed('a', 0), uuidSeed('a', 0));
      final shape = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-8[0-9a-f]{3}-[0-9a-f]{12}$',
      );
      for (var seed = 0; seed < 8; seed++) {
        expect(
          shape.hasMatch(uuidSeed('s', seed)),
          isTrue,
          reason: 'seed $seed must render a canonical UUID shape',
        );
      }
      expect(uuidSeed('a', 0), isNot(uuidSeed('a', 1)));
      expect(uuidSeed('a', 0), isNot(uuidSeed('b', 0)));
    });
  });
}
