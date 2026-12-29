// Mirrored pair for `lib/src/emission/polymorphic_patch_emitter.dart`
// (AGENTS.md rule 9) covering the pointer-constant plumbing.
//
// `changedPaths` folds each field's ELEMENT pointers under its wire name
// (#846, #1001), so `/offers/offer-42` and `/offers` both reach the merge
// algebra. The head pointer is the `static const String <field>Pointer` the
// owning ENTITY declares, so the patch class reads the constant instead of
// re-emitting `'/offers'` — the #802/#803 dedup "a composed field owns exactly
// ONE pointer literal", which #1001's element pointers reopened by adding this
// second site.
//
// The allocation is an OPTIONAL input on every `emit*` path: a caller driving
// the emitter directly (the golden suites do) has no entity class to read the
// constant from, so it must keep the literal rather than emit an undeclared
// name. Both halves are pinned here, on all four emit paths a patch class takes.

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

const _emitter = PolymorphicPatchEmitter();

NameTypeClassComment _field(String name, String type) =>
    NameTypeClassComment(name, type, '');

List<NameTypeClassComment> _fields() => [
  _field('id', 'String'),
  _field('offers', 'List<String>'),
];

/// The `static const String <field>Pointer` allocation the entity class
/// declares, in the shape `JsonPointerEmitter.pointerConstNames` publishes for
/// a node: field name -> constant member name.
const _allocation = <String, String>{
  'id': 'idPointer',
  'offers': 'offersPointer',
};

/// Collapses formatting whitespace (line wrapping) so an assertion pins the
/// TOKENS the emitter chooses rather than the shape `dart_style` happens to
/// produce for a long line. Every mutation rule these assertions guard flips a
/// token, never whitespace.
String _tokens(String source) => source.replaceAll(RegExp(r'\s+'), ' ');

/// The `changedPaths` body of [source], so an assertion cannot be satisfied by
/// an unrelated member that happens to carry the same tokens.
String _changedPathsOf(String source) {
  final start = source.indexOf('Set<String> get changedPaths');
  expect(start, isNonNegative, reason: 'the class declares changedPaths');
  final end = source.indexOf('}', source.indexOf('return paths;', start));
  return _tokens(source.substring(start, end));
}

void main() {
  group('changedPaths reads the declared pointer constants (#802, #803)', () {
    test('a standalone patch folds deltas under the entity constant', () {
      final source = _emitter.emitStandalone(
        name: 'Product',
        fields: _fields(),
        pointerConstNames: _allocation,
      );
      final changedPaths = _changedPathsOf(source);

      // One arm per field: an EMPTY element pointer is the field itself (a
      // whole-value set), anything longer is an element beneath it (a delta).
      expect(
        changedPaths,
        contains(
          "pointer.isEmpty ? Product.idPointer : "
          "'\${Product.idPointer}\$pointer'",
        ),
      );
      expect(
        changedPaths,
        contains(
          "pointer.isEmpty ? Product.offersPointer : "
          "'\${Product.offersPointer}\$pointer'",
        ),
      );
      // The literal is what the constant replaced: it must not reappear here.
      expect(changedPaths, isNot(contains("'/id'")));
      expect(changedPaths, isNot(contains("'/offers'")));
    });

    test('a subtype patch uses the SUBTYPE entity constant', () {
      final source = _emitter.emitSubtypePatch(
        subtypeName: 'Offer',
        rootName: 'Product',
        fields: _fields(),
        sharedFields: const ['id'],
        pointerConstNames: _allocation,
      );

      expect(
        _changedPathsOf(source),
        contains('Offer.idPointer'),
        reason: 'the constant lives on the class the patch patches',
      );
      expect(_changedPathsOf(source), isNot(contains('Product.idPointer')));
    });

    test('the root shared patch and an intermediate patch use their own '
        'entity constant', () {
      final root = _emitter.emitRoot(
        rootName: 'Note',
        fields: _fields(),
        subtypeNames: const ['Leaf'],
        pointerConstNames: _allocation,
      );
      expect(root, contains('Note.idPointer'));
      expect(root, contains('Note.offersPointer'));

      final intermediate = _emitter.emitIntermediatePatch(
        name: 'Sys',
        rootName: 'Event',
        basePatchName: 'EventPatch',
        fields: _fields(),
        sharedFields: const ['id'],
        leafNames: const ['Leaf'],
        pointerConstNames: _allocation,
      );
      expect(intermediate, contains('Sys.idPointer'));
      expect(intermediate, contains('Sys.offersPointer'));
    });

    test('without an allocation the field literal stays', () {
      final changedPaths = _changedPathsOf(
        _emitter.emitStandalone(name: 'Product', fields: _fields()),
      );

      expect(
        changedPaths,
        contains(r"pointer.isEmpty ? '/id' : '/id$pointer'"),
      );
      expect(
        changedPaths,
        contains(r"pointer.isEmpty ? '/offers' : '/offers$pointer'"),
      );
      expect(changedPaths, isNot(contains('idPointer')));
    });

    test('a field the allocation does not name keeps the literal', () {
      // A computed member is not part of the entity's pointer allocation, and a
      // half-populated map must degrade per FIELD rather than emit an
      // undeclared constant for the one it does not name.
      final changedPaths = _changedPathsOf(
        _emitter.emitStandalone(
          name: 'Product',
          fields: _fields(),
          pointerConstNames: const {'id': 'idPointer'},
        ),
      );

      expect(changedPaths, contains('Product.idPointer'));
      expect(
        changedPaths,
        contains(
          r"paths.add(pointer.isEmpty ? '/offers' : '/offers$pointer');",
        ),
      );
    });
  });

  group('nested Zorphy node fields travel as wire maps (#1035)', () {
    // The node set is the library's codec surface: a field of one of these
    // types is a nested wire map, exactly like the entity boundary codec.
    const emitter = PolymorphicPatchEmitter(nodeTypes: {'Address', 'Tag'});

    List<NameTypeClassComment> nodeFields() => [
      _field('address', 'Address'),
      _field('optAddress', 'Address?'),
      _field('tags', 'List<Tag>'),
    ];

    test('fromWire decodes a node field through its own fromWire', () {
      final source = _tokens(
        emitter.emitStandalone(name: 'Doc', fields: nodeFields()),
      );

      expect(source, contains('final map = ZorphyPatchWire.asObject('));
      // #1451 item 4: the nested node decode forwards the recursion policy.
      expect(
        source,
        contains(
          'Address.fromWire( map, mode: mode, maxDepth: maxDepth, '
          'depth: (depth) + 1, ).fold<Address?>',
        ),
      );
      // The nested decode's violations are re-pathed under the field pointer.
      expect(source, contains('ZorphyPatchWire.prefix(error.violations, '));
      // The atomic-instance read it replaces must be gone for node fields.
      expect(source, isNot(contains('ZorphyPatchWire.as<Address>(')));
    });

    test('toWire encodes a node field through its own toWire', () {
      final source = _tokens(
        emitter.emitStandalone(name: 'Doc', fields: nodeFields()),
      );

      expect(
        source,
        contains("wire['address'] = this.address.valueOrNull?.toWire();"),
      );
      expect(
        source,
        contains('?.map((element) => element.toWire())'),
        reason: 'a node element inside a collection encodes through toWire',
      );
    });

    test('a collection of nodes decodes element-wise', () {
      final source = _tokens(
        emitter.emitStandalone(name: 'Doc', fields: nodeFields()),
      );

      expect(source, contains('ZorphyPatchWire.listValue<Tag>('));
      expect(
        source,
        contains(
          'Tag.fromWire( map, mode: mode, maxDepth: maxDepth, '
          'depth: (depth) + 1, ).fold<Tag?>',
        ),
      );
    });

    test('without a node set the scalar is-test read stays', () {
      // The default emitter has no hierarchy to consult, so a type it cannot
      // prove is a node keeps the atomic-instance behavior.
      final source = _tokens(
        _emitter.emitStandalone(
          name: 'Doc',
          fields: [_field('address', 'Address')],
        ),
      );

      expect(source, contains('ZorphyPatchWire.as<Address>('));
      expect(source, isNot(contains('Address.fromWire(')));
    });
  });

  group('a wire type outside the hierarchy travels as a wire map (#1182)', () {
    // `PriceWire` belongs to no emitted hierarchy: it declares the Zorphy wire
    // contract itself, which the resolver records per field in
    // `wireElementTypes`. The patch must classify it exactly like the boundary
    // codec does — through `fromWire` / `toWire`, never an atomic `as<T>`.
    const emitter = PolymorphicPatchEmitter();

    List<NameTypeClassComment> wireFields() => [
      NameTypeClassComment(
        'price',
        'PriceWire',
        '',
        wireElementTypes: {'PriceWire'},
      ),
      NameTypeClassComment(
        'optPrice',
        'PriceWire?',
        '',
        wireElementTypes: {'PriceWire'},
      ),
      NameTypeClassComment(
        'prices',
        'List<PriceWire>',
        '',
        wireElementTypes: {'PriceWire'},
      ),
      NameTypeClassComment(
        'priceMap',
        'Map<String, PriceWire>',
        '',
        wireElementTypes: {'PriceWire'},
      ),
    ];

    test('fromWire decodes a wire type through its own fromWire', () {
      final source = _tokens(
        emitter.emitStandalone(name: 'Doc', fields: wireFields()),
      );

      expect(
        source,
        contains(
          'PriceWire.fromWire( map, mode: mode, maxDepth: maxDepth, '
          'depth: (depth) + 1, ).fold<PriceWire?>',
        ),
      );
      expect(source, contains('ZorphyPatchWire.prefix(error.violations, '));
      expect(
        source,
        isNot(contains('ZorphyPatchWire.as<PriceWire>(')),
        reason: 'the wire carries a map, so an atomic read always violates',
      );
    });

    test('toWire encodes a wire type through its own toWire', () {
      final source = _tokens(
        emitter.emitStandalone(name: 'Doc', fields: wireFields()),
      );

      expect(
        source,
        contains("wire['price'] = this.price.valueOrNull?.toWire();"),
      );
      expect(
        source,
        contains('?.map((element) => element.toWire())'),
        reason: 'a wire element inside a collection encodes through toWire',
      );
    });

    test('a collection of wire types decodes element-wise', () {
      final source = _tokens(
        emitter.emitStandalone(name: 'Doc', fields: wireFields()),
      );

      expect(source, contains('ZorphyPatchWire.listValue<PriceWire>('));
      expect(
        source,
        contains(
          'PriceWire.fromWire( map, mode: mode, maxDepth: maxDepth, '
          'depth: (depth) + 1, ).fold<PriceWire?>',
        ),
      );
    });

    test('a map value of a wire type decodes entry-wise', () {
      final source = _tokens(
        emitter.emitStandalone(name: 'Doc', fields: wireFields()),
      );

      expect(source, contains('ZorphyPatchWire.mapValue<String, PriceWire>('));
      expect(
        source,
        contains(
          'decodeKey: (key, keyPath, violations) => '
          'ZorphyPatchWire.as<String>(key, keyPath, violations)',
        ),
      );
      expect(
        source,
        contains(
          'decodeValue: (entry, entryPath, violations) => (() { '
          'final map = ZorphyPatchWire.asObject( entry, entryPath, '
          'violations, )',
        ),
      );
    });
  });
}
