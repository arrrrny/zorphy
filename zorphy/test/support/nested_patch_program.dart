// Shared program builder for the nested-Zorphy-field patch proof
// (zorphy#1035, extended by zorphy#1182: a wire type that belongs to no
// hierarchy still travels as its wire map on both codecs).
//
// Both `test/runtime/nested_patch_wire_evaluated_test.dart` and the
// wire-capability matrix's patch path run this program: it composes the REAL
// emitter output (`BoundaryCodecEmitter` for both nodes,
// `PolymorphicPatchEmitter` for the patch) into hand-shaped classes and
// asserts the nested field round-trips as a wire map.

import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

/// The marker the generated program prints after every check ran.
const String nestedPatchMarker = 'NESTED PATCH CHECKS PASSED';

ZorphyNodeIr _node(String className, {required ArchetypeKind archetype}) =>
    ZorphyNodeIr(
      className: className,
      cleanName: className.replaceAll(r'$', ''),
      archetype: archetype,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: className.replaceAll(r'$', ''),
      principalKeyFields: const [],
      replaySafe: null,
      isSyntheticLeaf: false,
    );

const _known = {'Child', 'Parent'};

const _fields = <String, List<BoundaryField>>{
  r'$Child': [
    BoundaryField(name: 'sku', type: 'String'),
    BoundaryField(name: 'price', type: 'double'),
  ],
  r'$Parent': [
    BoundaryField(name: 'id', type: 'String'),
    BoundaryField(name: 'child', type: 'Child'),
    BoundaryField(name: 'children', type: 'List<Child>'),
    // A wire type outside the hierarchy: it declares the Zorphy wire contract
    // itself, which the resolver records here (zorphy#1182).
    BoundaryField(
      name: 'price',
      type: 'PriceWire',
      wireElementTypes: {'PriceWire'},
    ),
    // The same wire type as a Set ELEMENT: the classifier must forward
    // `wireElementTypes` here too, or the entity encodes live instances while
    // the patch reader requires element maps (review finding on #1183).
    BoundaryField(
      name: 'prices',
      type: 'Set<PriceWire>',
      wireElementTypes: {'PriceWire'},
    ),
  ],
};

String _codecFor(String className, ArchetypeKind archetype) =>
    ZorphyEmitter().emitSpecs(
      const BoundaryCodecEmitter().emitJsonAliases(
        _node(className, archetype: archetype),
        _fields,
        additionalNodes: _known,
      ),
    );

String _patchFor() =>
    const PolymorphicPatchEmitter(nodeTypes: _known).emitStandalone(
      name: 'Parent',
      fields: [
        NameTypeClassComment('id', 'String', ''),
        NameTypeClassComment('child', 'Child', ''),
        NameTypeClassComment('children', 'List<Child>', ''),
        NameTypeClassComment(
          'price',
          'PriceWire',
          '',
          wireElementTypes: {'PriceWire'},
        ),
        NameTypeClassComment(
          'prices',
          'Set<PriceWire>',
          '',
          wireElementTypes: {'PriceWire'},
        ),
      ],
    );

String _indent(String text) => text
    .split('\n')
    .map((line) => line.trimRight().isEmpty ? '' : '  $line')
    .join('\n');

const _checks = r'''
void check(bool condition, String message) {
  if (!condition) throw StateError('FAILED: $message');
}

void main() {
  final child = Child.fromTrusted(sku: 'a', price: 1.5);
  final parent = Parent.fromTrusted(
    id: 'p1',
    child: child,
    children: <Child>[child],
    price: const PriceWire(1.5),
    prices: <PriceWire>{const PriceWire(1.5)},
  );

  // The entity's Set element travels as the wire type's own map, never as a
  // live instance: the patch reader requires a map for every Set element.
  final parentWire = parent.toWire();
  check(parentWire['prices'] is List, 'the entity Set encodes as a List');
  check(
    (parentWire['prices'] as List).single is Map,
    'the entity Set element encodes as a wire map, not a live instance',
  );

  // The issue's exact repro: the patch decodes an ENTITY wire map, whose
  // nested field is a map, not a live instance.
  final fromEntity = ParentPatch.fromWire(parent.toWire());
  check(fromEntity.isOk, 'a patch decodes an entity wire map');
  final decodedEntity = fromEntity.getOrThrow();
  check(
    decodedEntity.child.valueOrNull?.sku == 'a',
    'the nested field decoded through Child.fromWire',
  );
  check(
    decodedEntity.children.valueOrNull?.single.sku == 'a',
    'a nested collection element decoded through Child.fromWire',
  );
  check(
    decodedEntity.prices.valueOrNull?.single.amount == 1.5,
    'a Set element decoded through PriceWire.fromWire',
  );

  // Patch encode -> JSON transport hop -> patch decode -> apply.
  final patch = ParentPatch(
    child: PatchValue.set(Child.fromTrusted(sku: 'b', price: 2)),
    children: PatchValue.set(<Child>[
      Child.fromTrusted(sku: 'c', price: 3),
    ]),
  );
  final wire = patch.toWire();
  check(wire['child'] is Map, 'a nested patch field encodes as its wire map');
  final afterJson = jsonDecode(jsonEncode(wire)) as Map<String, Object?>;
  final applied = ParentPatch.fromWire(afterJson).getOrThrow().apply(parent);
  check(applied.child.sku == 'b', 'the nested patch round-trips');
  check(applied.children.single.sku == 'c', 'a nested element round-trips');

  // A corrupt nested map is a re-pathed violation, never a cast error.
  final bad = ParentPatch.fromWire(<String, Object?>{
    'child': <String, Object?>{'sku': 7, 'price': 1},
  });
  check(!bad.isOk, 'a corrupt nested map is a violation');
  final violation = (bad as BoundaryErr<ParentPatch>).violations.single;
  check(
    violation.path == '/child/sku',
    'the nested violation is re-pathed (got ${violation.path})',
  );

  // A non-map nested value is a typed answer, not a throw.
  final notMap = ParentPatch.fromWire(<String, Object?>{'child': 'x'});
  check(!notMap.isOk, 'a non-map nested value is a violation');

  // A WIRE type outside the hierarchy is a wire type on BOTH codecs (#1182):
  // the entity decodes it today, and the patch must decode/encode the SAME map
  // instead of treating it as an atomic live instance.
  final wireMap = <String, Object?>{
    'id': 'p1',
    'child': child.toWire(),
    'children': <Object?>[child.toWire()],
    'price': <String, Object?>{'amount': 1.5},
    'prices': <Object?>[
      <String, Object?>{'amount': 1.5},
    ],
  };
  final entityDecoded = Parent.fromWire(wireMap);
  check(entityDecoded.isOk, 'the entity decodes a wire-type field');
  check(
    entityDecoded.getOrThrow().price.amount == 1.5,
    'the entity decoded PriceWire through its own fromWire',
  );
  check(
    entityDecoded.getOrThrow().prices.single.amount == 1.5,
    'the entity decoded a Set element through PriceWire.fromWire',
  );

  final patchDecoded = ParentPatch.fromWire(wireMap);
  check(
    patchDecoded.isOk,
    'the patch decodes a wire type outside its hierarchy',
  );
  final decodedPrice = patchDecoded.getOrThrow().price.valueOrNull;
  check(
    decodedPrice != null && decodedPrice.amount == 1.5,
    'the patch field decoded through PriceWire.fromWire',
  );
  final decodedPrices = patchDecoded.getOrThrow().prices.valueOrNull;
  check(
    decodedPrices != null && decodedPrices.single.amount == 1.5,
    'the patch Set element decoded through PriceWire.fromWire',
  );

  final encodedPatch = ParentPatch(
    price: PatchValue.set(const PriceWire(2.5)),
    prices: PatchValue.set(<PriceWire>{const PriceWire(2.5)}),
  ).toWire();
  check(
    encodedPatch['price'] is Map,
    'a wire-type patch field encodes as a wire map',
  );
  check(
    encodedPatch['prices'] is List &&
        (encodedPatch['prices'] as List).single is Map,
    'a wire-type Set element encodes as a wire map',
  );
  final roundTripped = ParentPatch.fromWire(
    jsonDecode(jsonEncode(encodedPatch)) as Map<String, Object?>,
  ).getOrThrow();
  check(
    roundTripped.price.valueOrNull?.amount == 2.5,
    'the wire-type patch round-trips',
  );
  check(
    roundTripped.prices.valueOrNull?.single.amount == 2.5,
    'the wire-type Set element round-trips',
  );

  final corrupt = ParentPatch.fromWire(<String, Object?>{
    'price': <String, Object?>{'amount': 'x'},
  });
  check(!corrupt.isOk, 'a corrupt wire map is a violation');
  final wireViolation = (corrupt as BoundaryErr<ParentPatch>).violations.single;
  check(
    wireViolation.path == '/price/amount',
    'the wire violation is re-pathed (got ${wireViolation.path})',
  );

  print('NESTED PATCH CHECKS PASSED');
}
''';

/// A complete, runnable Dart program proving the nested patch wire contract.
String nestedPatchProgram() {
  final helpers = ZorphyEmitter().emitSpecs(BoundaryCodecEmitter.helperSpecs());
  return '''
// GENERATED BY test/support/nested_patch_program.dart.
import 'dart:convert';

import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Child {
  const Child.fromTrusted({required this.sku, required this.price});

  final String sku;
  final double price;

${_indent(_codecFor(r'$Child', ArchetypeKind.value))}
}

final class Parent {
  const Parent.fromTrusted({
    required this.id,
    required this.child,
    required this.children,
    required this.price,
    required this.prices,
  });

  final String id;
  final Child child;
  final List<Child> children;
  final PriceWire price;
  final Set<PriceWire> prices;

  Parent copyWith({
    String? id,
    Child? child,
    List<Child>? children,
    PriceWire? price,
    Set<PriceWire>? prices,
  }) =>
      Parent.fromTrusted(
        id: id ?? this.id,
        child: child ?? this.child,
        children: children ?? this.children,
        price: price ?? this.price,
        prices: prices ?? this.prices,
      );

${_indent(_codecFor(r'$Parent', ArchetypeKind.entity))}
}

/// A wire type that belongs to NO emitted hierarchy: it declares the Zorphy
/// wire contract itself (static `fromWire` -> `ZorphyBoundaryResult`, instance
/// `toWire`), the shape zuraffa_codegen#1156 emits for a union's GraphQL wire
/// interface (zorphy#1182).
final class PriceWire {
  const PriceWire(this.amount);

  final double amount;

  static ZorphyBoundaryResult<PriceWire> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final violations = <FieldViolation>[];
    final amount = ZorphyPatchWire.asDouble(raw['amount'], '/amount', violations);
    if (violations.isNotEmpty) {
      return BoundaryErr<PriceWire>(
        targetType: 'PriceWire',
        violations: violations,
      );
    }
    return BoundaryOk<PriceWire>(PriceWire(amount!));
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'amount': amount};
}

${_indent(_patchFor())}

$helpers
$_checks
''';
}
