// Supplement suite for `ArchetypeComposer` (specs/440 row 40).
//
// Pins the composer wiring behaviors the #226 review-finding goldens leave
// unobserved: the `_sentinel` declaration scope, the per-archetype patch/mock
// boundary, the `codecNodes`-gated top-level surface blocks, the morphing
// intent skip, and the fail-closed pruned-generic guard including every
// text shape `_wireTypeBase` claims to understand.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _field(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node({
  required String name,
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool isRoot = false,
  bool concreteLeaf = true,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<String> typeParameters = const [],
  String? principalKey,
}) {
  return ZorphyNodeIr(
    className: '\$$name',
    cleanName: name,
    archetype: archetype,
    isSealedRoot: isRoot,
    isAbstractIntermediate: !isRoot && !concreteLeaf,
    isConcreteLeaf: concreteLeaf,
    superTypes: superTypes,
    directSubTypes: directSubTypes,
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: name.toLowerCase(),
    fields: fields,
    typeParameters: typeParameters,
    principalKey: principalKey,
  );
}

String _compose(
  List<ZorphyNodeIr> roots, {
  List<ZorphyNodeIr> extraNodes = const [],
}) {
  return const ArchetypeComposer().compose(
    PolymorphicIr(
      nodes: {
        for (final n in <ZorphyNodeIr>[...roots, ...extraNodes])
          n.className: n,
      },
      roots: roots,
      diagnostics: const [],
    ),
  );
}

/// A generic subtree: `Slice<T>` declares `T`, and its leaf hangs off it via
/// `superTypes`, so `underGeneric` prunes BOTH — a composed field may not
/// name either. The leaf must ride in `ir.nodes` too, exactly as the
/// resolver's output carries every visited node.
List<ZorphyNodeIr> _sliceFixture() {
  final subs = <ZorphyNodeIr>[];
  final slice = _node(
    name: 'Slice',
    isRoot: true,
    concreteLeaf: false,
    typeParameters: ['T'],
    directSubTypes: subs,
  );
  final leaf = _node(name: 'SliceLeaf', superTypes: [slice]);
  subs.add(leaf);
  return [slice, leaf];
}

/// A second pruned subtree carrying the lookalike names `nabl`/`ab` that an
/// over-eager `_wireTypeBase` substring would carve out of `Listenable` and
/// `Mappabl`.
List<ZorphyNodeIr> _taggedFixture() {
  final subs = <ZorphyNodeIr>[];
  final tagged = _node(
    name: 'Tagged',
    isRoot: true,
    concreteLeaf: false,
    typeParameters: ['V'],
    directSubTypes: subs,
  );
  final nabl = _node(name: 'nabl', superTypes: [tagged]);
  final ab = _node(name: 'ab', superTypes: [tagged]);
  subs
    ..add(nabl)
    ..add(ab);
  return [tagged, nabl, ab];
}

void main() {
  group('ArchetypeComposer — sentinel scope', () {
    test('a nullable leaf field requests the copyWith sentinel', () {
      final task = _node(
        name: 'Task',
        fields: [_field('note', 'String', nullable: true)],
      );
      expect(_compose([task]), contains('_ZorphyCopyWithSentinel'));
    });

    test('a plain dynamic field also requests the sentinel (#433)', () {
      final ping = _node(
        name: 'Ping',
        fields: [_field('payload', 'dynamic')],
      );
      expect(_compose([ping]), contains('_ZorphyCopyWithSentinel'));
    });

    test('an all-non-nullable library declares no sentinel', () {
      final pong = _node(name: 'Pong', fields: [_field('id', 'String')]);
      expect(_compose([pong]), isNot(contains('_ZorphyCopyWithSentinel')));
    });

    test('an intent nullable field does NOT request a sentinel', () {
      // Intents carry no copyWith; scanning their leaves for nullables would
      // force an unreferenced `_sentinel` into the entity library beside them.
      final move = _node(
        name: 'MoveIntent',
        archetype: ArchetypeKind.intent,
        fields: [_field('dir', 'String', nullable: true)],
      );
      final tray = _node(name: 'Tray', fields: [_field('id', 'String')]);
      expect(
        _compose([move, tray]),
        isNot(contains('_ZorphyCopyWithSentinel')),
      );
    });

    test('the sentinel is declared once per library, on the first hierarchy',
        () {
      final a = _node(name: 'Alpha', fields: [_field('id', 'String')]);
      final b = _node(
        name: 'Beta',
        fields: [_field('note', 'String', nullable: true)],
      );
      final code = _compose([a, b]);
      expect(
        RegExp(r'class _ZorphyCopyWithSentinel').allMatches(code).length,
        1,
        reason: 'a second declaration is a duplicate_definition',
      );
    });
  });

  group('ArchetypeComposer — patch/mock archetype boundary', () {
    test('a standalone entity gets its patch, mock fixture, and descriptor',
        () {
      final dom = _node(
        name: 'Dom',
        fields: [_field('id', 'String')],
        principalKey: 'id',
      );
      final code = _compose([dom]);
      expect(code, contains('DomPatch'));
      expect(code, contains('DomMockData'));
      expect(code, contains('_DomDescriptor'));
    });

    test('a state hierarchy gets its root and leaf patch surface', () {
      final subs = <ZorphyNodeIr>[];
      final gear = _node(
        name: 'Gear',
        archetype: ArchetypeKind.state,
        isRoot: true,
        concreteLeaf: false,
        directSubTypes: subs,
      );
      subs.add(_node(name: 'Cog', superTypes: [gear]));
      final code = _compose([gear]);
      expect(code, contains('GearPatch'));
      // The leaf's OWN patch class declaration — the name alone rides in the
      // root patch's dispatch arms, so it stays present even when the
      // concrete-leaf `emitSubtypePatch` fragment is never appended.
      expect(code, contains('final class CogPatch extends GearPatch'));
    });

    test('a value root gets mock fixtures but no patch class', () {
      final gem = _node(
        name: 'Gem',
        archetype: ArchetypeKind.value,
        fields: [_field('cut', 'String')],
      );
      final code = _compose([gem]);
      expect(code, contains('GemMockData'));
      expect(code, isNot(contains('class GemPatch')));
    });

    test('a generic root skips the mock and patch loop entirely', () {
      final subs = <ZorphyNodeIr>[];
      final wrap = _node(
        name: 'Wrap',
        isRoot: true,
        concreteLeaf: false,
        typeParameters: ['T'],
        directSubTypes: subs,
      );
      subs.add(_node(name: 'WInt', superTypes: [wrap]));
      final code = _compose([wrap]);
      expect(code, isNot(contains('WrapMockData')));
      expect(code, isNot(contains('WrapPatch')));
    });
  });

  group('ArchetypeComposer — codecNodes-gated top-level surfaces', () {
    test('a plain value library carries its Lenses and Fields classes', () {
      final prod = _node(
        name: 'Prod',
        archetype: ArchetypeKind.value,
        fields: [_field('id', 'String'), _field('price', 'double')],
      );
      final code = _compose([prod]);
      expect(code, contains('class ProdLenses'));
      expect(code, contains('class ProdFields'));
    });

    test('a library with no codec node carries neither orphan surface', () {
      // Only a generic dispatch root receives the walk — `codecNodes` is
      // empty, so the helper/lens/fields block must stay closed even though
      // `Free` sits in `ir.nodes` as a concrete value.
      final subs = <ZorphyNodeIr>[];
      final gen = _node(
        name: 'Gen',
        isRoot: true,
        concreteLeaf: false,
        typeParameters: ['T'],
        directSubTypes: subs,
      );
      subs.add(_node(name: 'GenLeaf', superTypes: [gen]));
      final free = _node(
        name: 'Free',
        archetype: ArchetypeKind.value,
        fields: [_field('v', 'String')],
      );
      final code = _compose([gen], extraNodes: [free]);
      expect(code, isNot(contains('class FreeLenses')));
      expect(code, isNot(contains('class FreeFields')));
    });
  });

  group('ArchetypeComposer — morphing archetype boundary', () {
    test('sibling entity leaves morph through changeTo', () {
      final subs = <ZorphyNodeIr>[];
      final root = _node(
        name: 'Br',
        isRoot: true,
        concreteLeaf: false,
        directSubTypes: subs,
      );
      subs
        ..add(_node(name: 'B1', superTypes: [root]))
        ..add(_node(name: 'B2', superTypes: [root]));
      expect(_compose([root]), contains('changeTo'));
      // Same kill as the state hierarchy above, on the entity pipeline: the
      // leaf patch CLASS must be in the output, not just the name.
      expect(_compose([root]), contains('final class B1Patch extends BrPatch'));
    });

    test('sibling intent leaves never receive changeTo', () {
      final subs = <ZorphyNodeIr>[];
      final cmd = _node(
        name: 'Cmd',
        archetype: ArchetypeKind.intent,
        isRoot: true,
        concreteLeaf: false,
        directSubTypes: subs,
      );
      subs
        ..add(
          _node(
            name: 'DoIntent',
            archetype: ArchetypeKind.intent,
            superTypes: [cmd],
          ),
        )
        ..add(
          _node(
            name: 'UndoIntent',
            archetype: ArchetypeKind.intent,
            superTypes: [cmd],
          ),
        );
      expect(_compose([cmd]), isNot(contains('changeTo')));
    });
  });

  group('ArchetypeComposer — pruned-generic field guard', () {
    void expectPrunedThrow(String fieldType) {
      final holder = _node(name: 'Holder', fields: [_field('x', fieldType)]);
      final slice = _sliceFixture();
      expect(
        () => _compose(
          [slice.first, holder],
          extraNodes: slice.sublist(1),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            contains('SliceLeaf sits inside a generic subtree'),
          ),
        ),
        reason: 'a field naming $fieldType targets a pruned codec node. The '
            'GUARD must reject it: Dart RangeError implements ArgumentError, '
            'so a mangled `_wireTypeBase` unwrap crashing on substring would '
            'still satisfy a type-only throwsArgumentError check — only the '
            'guard message distinguishes reject-from-mis-unwrap.',
      );
    }

    test('a field naming a pruned node throws — bare, nullable, and nested '
        'spellings', () {
      for (final type in [
        'SliceLeaf',
        'SliceLeaf?',
        'List<SliceLeaf>',
        'List<SliceLeaf?>',
        'Map<String, SliceLeaf>',
      ]) {
        expectPrunedThrow(type);
      }
    });

    test('the rejection message names the generic-narrowing remedy', () {
      final holder = _node(name: 'Holder', fields: [_field('x', 'SliceLeaf')]);
      final slice = _sliceFixture();
      expect(
        () => _compose([slice.first, holder], extraNodes: slice.sublist(1)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            allOf(
              contains('SliceLeaf sits inside a generic subtree'),
              contains('non-generic'),
            ),
          ),
        ),
      );
    });

    test('lookalike generic spellings stay unclassified (the unwrap is '
        'balanced List<...>/Map<...> only)', () {
      final holder = _node(
        name: 'Holder',
        fields: [
          _field('a', 'Set<SliceLeaf>'),
          _field('b', 'Map<String>'),
          _field('c', 'Listenable'),
          _field('d', 'Mappabl'),
          _field('e', 'String'),
          // A two-argument generic that is NOT `Map<`: taking `endsWith('>')`
          // as sufficient to unwrap (the `&&`→`||` mutant) would carve this
          // down to `SliceLeaf` and reject the library that composes fine.
          _field('f', 'Pair<String, SliceLeaf>'),
        ],
      );
      final slice = _sliceFixture();
      final tagged = _taggedFixture();
      final code = _compose(
        [slice.first, tagged.first, holder],
        extraNodes: [...slice.sublist(1), ...tagged.sublist(1)],
      );
      expect(code, contains('class Holder'));
    });

    test('an IR whose roots are empty composes to nothing', () {
      final orphan = _node(name: 'Orphan', fields: [_field('id', 'String')]);
      expect(_compose(const [], extraNodes: [orphan]), isEmpty);
    });
  });
}
