// Pair for zorphy/lib/src/emission/json_pointer_emitter_internal.dart — the
// part of json_pointer_emitter.dart holding `_JsonPointerFields`
// (_visibleFields / _subtypeOnlyFields). Un-grandfathered by arrrrny/zorphy#1595,
// which memoizes `_visibleFields` per emitter instance.
//
// These tests exercise the memoized classification through the public emitter:
// the ancestor walk in `_visibleFields` (inherited fields via `superTypes`,
// which the existing emission test does not cover) and the per-leaf walk in
// `_subtypeOnlyFields` (subtype-only dispatch). The #1595 memo must return
// exactly what the pure function returned, so a cache that dropped, mis-keyed,
// or stale-served a node's fields fails here — the anti-mask for the memo.
import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {String? wireName}) =>
    ZorphyFieldIr(name: name, type: type, wireName: wireName);

ZorphyNodeIr _node(
  String className, {
  String lib = 'test.dart',
  bool concreteLeaf = true,
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: '$lib#$className',
  cleanName: concreteTypeName(className),
  archetype: ArchetypeKind.entity,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: const ['id'],
  fields: fields,
  typeParameters: const [],
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

/// Renders every `resolvePath` the emitter produces inside a probe class.
String _render(PolymorphicIr ir) => ZorphyEmitter().emitSpecs([
  Class((c) {
    c.name = '_Probe';
    c.methods.addAll(JsonPointerEmitter(ir).resolvePathMethods().values);
  }),
]);

void main() {
  test(
    'an inherited field from a superType is emitted as visible (#1595 memo)',
    () {
      // `id` is declared on the ancestor, not on $Der, so it reaches $Der's
      // resolver only through _visibleFields' superTypes walk. The memo must
      // return the ancestor's field exactly as the pure function did.
      final base = _node(r'$Base', fields: [_fld('id', 'String')]);
      final derived = _node(
        r'$Der',
        superTypes: [base],
        fields: [_fld('extra', 'String')],
      );

      // Assert on the $Der resolver ALONE: $Base's own render supplies `id`
      // regardless of inheritance, so a broken superTypes walk is masked when
      // the combined output is searched (review of #1595).
      final methods = JsonPointerEmitter(_ir([base, derived]))
          .resolvePathMethods()
          .entries
          .where((e) => e.key.endsWith(r'$Der'))
          .toList();
      expect(methods, hasLength(1), reason: 'one \$Der resolver entry');
      final code = ZorphyEmitter().emitSpecs([
        Class((c) {
          c.name = '_Probe';
          c.methods.add(methods.single.value);
        }),
      ]);

      expect(code, contains('extra'), reason: 'own field missing:\n$code');
      expect(
        code,
        contains('id'),
        reason:
            'inherited (ancestor) field missing from the \$Der '
            'resolver alone:\n$code',
      );
    },
  );

  test('an inherited field is emitted as a pointer constant too (#1595 memo)', () {
    // pointerConstFields is the other _visibleFields caller: the ancestor's
    // field must get a constant on the owning class, computed through the same
    // memoized map.
    final base = _node(r'$Base', fields: [_fld('id', 'String')]);
    final derived = _node(
      r'$Der',
      superTypes: [base],
      fields: [_fld('extra', 'String')],
    );

    // Assert on the $Der constants ALONE: $Base declares its own '/id'
    // constant, so the combined output passes even when $Der loses the
    // inherited field (review of #1595).
    final consts = JsonPointerEmitter(_ir([base, derived]))
        .pointerConstFields()
        .entries
        .where((e) => e.key.endsWith(r'$Der'))
        .toList();
    expect(consts, hasLength(1), reason: 'one \$Der constants entry');
    final joined = ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = '_Probe';
        c.fields.addAll(consts.single.value);
      }),
    ]);

    expect(
      joined,
      contains("'/id'"),
      reason: 'inherited const missing from the \$Der entry:\n$joined',
    );
    expect(joined, contains("'/extra'"));
  });

  test('a subtype-only field dispatches on the leaf via _subtypeOnlyFields', () {
    // `only` is not visible on the root but is on $Leaf, so the root's resolver
    // emits a dispatching read arm. This drives _subtypeOnlyFields' per-leaf
    // _visibleFields(leaf) calls — now memoised — and must still dispatch.
    final leaf = _node(r'$Leaf', fields: [_fld('only', 'String')]);
    final root = _node(
      r'$Root',
      concreteLeaf: false,
      directSubTypes: [leaf],
      allConcreteLeaves: [leaf],
      fields: const [],
    );

    final code = _render(_ir([root, leaf]));

    expect(
      code,
      contains('only'),
      reason: 'subtype-only field missing:\n$code',
    );
    expect(code, contains('Leaf _node => _node.only'));
  });
}
