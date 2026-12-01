// Unit tests for the IR-native JSON-Pointer resolver emitter (issue #230,
// mutation-coverage row 38).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.value,
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: const [],
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  fields: fields,
  typeParameters: typeParameters,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

Map<String, Method> _methods(List<ZorphyNodeIr> nodes) =>
    JsonPointerEmitter(_ir(nodes)).resolvePathMethods();

String _render(List<ZorphyNodeIr> nodes) =>
    ZorphyEmitter().emitSpecs(_methods(nodes).values.toList());

void main() {
  group('node selection', () {
    test('generic nodes, intents and self-declared resolvers are skipped', () {
      final methods = _methods([
        _node(r'$Generic', typeParameters: ['T']),
        _node(r'$SomeIntent', archetype: ArchetypeKind.intent),
        _node(r'$Own', fields: [_fld('resolvePath', 'int')]),
        _node(r'$Plain', fields: [_fld('id', 'String')]),
      ]);
      expect(methods.keys, [r'$Plain']);
    });

    test('sealed roots and abstract intermediates get resolvers too', () {
      final subs = <ZorphyNodeIr>[];
      final root = _node(r'$Base', concreteLeaf: false, directSubTypes: subs);
      final interSubs = <ZorphyNodeIr>[];
      subs.add(
        _node(
          r'$Middle',
          concreteLeaf: false,
          superTypes: [root],
          directSubTypes: interSubs,
        ),
      );
      interSubs.add(_node(r'$Leaf', superTypes: [subs.first]));
      final methods = _methods([root, ...subs, ...interSubs]);
      expect(methods.keys.toSet(), {r'$Base', r'$Middle', r'$Leaf'});
    });
  });

  group('visible arms', () {
    test('a concrete leaf reads through the getter and writes copyWith', () {
      final code = _render([
        _node(r'$Product', fields: [_fld('id', 'String')]),
      ]);
      expect(
        code,
        contains(
          'static ZorphyLens<Product, Object?>? resolvePath(String pointer)',
        ),
      );
      expect(code, contains("'/id' => ZorphyLens<Product, Object?>("));
      expect(code, contains("path: '/id',"));
      expect(code, contains('get: (root) => root.id,'));
      expect(
        code,
        contains('set: (root, value) => root.copyWith(id: value as String)'),
      );
      expect(code, contains('_ => null,'));
      expect(
        code,
        contains('Resolves a JSON Pointer into a [ZorphyLens] over [Product]'),
      );
    });

    test('nullable visible fields cast with the question mark', () {
      final code = _render([
        _node(r'$Product', fields: [_fld('note', 'String', nullable: true)]),
      ]);
      expect(
        code,
        contains('set: (root, value) => root.copyWith(note: value as String?)'),
      );
    });

    test('a sealed root writes through a switch over its concrete leaves', () {
      final subs = <ZorphyNodeIr>[];
      final root = _node(
        r'$Event',
        concreteLeaf: false,
        directSubTypes: subs,
        fields: [_fld('at', 'DateTime')],
      );
      subs
        ..add(_node(r'$Click', superTypes: [root]))
        ..add(_node(r'$Hover', superTypes: [root]));
      final code = _render([root, ...subs]);
      expect(code, contains('switch (root) {'));
      expect(
        code,
        contains('Click _node => _node.copyWith(at: value as DateTime)'),
      );
      expect(
        code,
        contains('Hover _node => _node.copyWith(at: value as DateTime)'),
      );
    });

    test('a field-less node answers null for every pointer', () {
      final code = _render([_node(r'$Empty')]);
      expect(code, contains('return switch (pointer) {'));
      expect(code, contains('_ => null,'));
      expect(code, isNot(contains("path: '")));
    });
  });

  group('nested delegation', () {
    test('a bare composed field descends through the child resolver', () {
      final code = _render([
        _node(r'$Address', fields: [_fld('street', 'String')]),
        _node(
          r'$Order',
          fields: [_fld('id', 'String'), _fld('ship', 'Address')],
        ),
      ]);
      // Only the `$Order` resolver carries nested fields, so the nested
      // machinery appears exactly once in the fragment.
      expect(code, contains("final separator = pointer.indexOf('/', 1);"));
      expect(code, contains('if (separator > 0) {'));
      expect(code, contains('final remainder = pointer.substring(separator);'));
      expect(code, contains("if (pointer.startsWith('/ship/')) {"));
      expect(code, contains('final nested = Address.resolvePath(remainder);'));
      expect(code, contains('if (nested == null) return null;'));
      expect(code, contains('ZorphyLens<Order, Address>('));
      expect(
        code,
        contains('set: (root, value) => root.copyWith(ship: value as Address)'),
      );
      expect(code, contains('.then(nested);'));
    });

    test('a nullable composed field stays a leaf — no descent block', () {
      final code = _render([
        _node(r'$Address', fields: [_fld('street', 'String')]),
        _node(r'$Order2', fields: [_fld('ship', 'Address', nullable: true)]),
      ]);
      expect(code, contains("'/ship' => ZorphyLens<Order2, Object?>("));
      expect(code, isNot(contains("'/ship/'")));
      expect(
        code,
        contains(
          'set: (root, value) => root.copyWith(ship: value as Address?)',
        ),
      );
    });

    test('collections, generic heads, commas and intents are not descent '
        'targets', () {
      final code = _render([
        _node(r'$Box', fields: [_fld('inner', 'int')]),
        _node(r'$SomeIntent', archetype: ArchetypeKind.intent),
        _node(r'$Tuple', typeParameters: const []),
        _node(
          r'$Holder',
          fields: [
            _fld('items', 'List<Box>'),
            _fld('pair', 'Map<String, Box>'),
            _fld('intent', 'SomeIntent'),
            _fld('unknown', 'Missing'),
            _fld('box', 'Box'),
          ],
        ),
      ]);
      expect(code, contains("if (pointer.startsWith('/box/')) {"));
      expect(code, isNot(contains("'/items/'")));
      expect(code, isNot(contains("'/pair/'")));
      expect(code, isNot(contains('SomeIntent.resolvePath')));
      expect(code, isNot(contains('Missing.resolvePath')));
    });

    test('a \$-marked composed type lowers to the clean descent target', () {
      final code = _render([
        _node(r'$Address', fields: [_fld('street', 'String')]),
        _node(r'$Order3', fields: [_fld('ship', r'$Address')]),
      ]);
      expect(code, contains('final nested = Address.resolvePath(remainder);'));
    });
  });

  group('subtype-only arms', () {
    test(
      'a field carried by some leaves dispatches with the null/root fallback',
      () {
        final subs = <ZorphyNodeIr>[];
        final root = _node(
          r'$Doc',
          concreteLeaf: false,
          directSubTypes: subs,
          fields: [_fld('id', 'String')],
        );
        subs
          ..add(
            _node(
              r'$Draft',
              superTypes: [root],
              fields: [_fld('version', 'int')],
            ),
          )
          ..add(_node(r'$Final', superTypes: [root]))
          ..add(
            _node(
              r'$Archived',
              superTypes: [root],
              fields: [_fld('version', 'int')],
            ),
          );
        final code = _render([root, ...subs]);
        // Root's own resolver: /id visible; /version subtype-only over Draft and
        // Archived while Final (and the root itself) fall through.
        expect(code, contains("'/version' => ZorphyLens<Doc, Object?>("));
        expect(code, contains('Draft _node => _node.version,'));
        expect(code, contains('Archived _node => _node.version,'));
        expect(code, contains('_ => null }'));
        expect(code, contains('_ => root'));
        expect(code, isNot(contains('Final _node => _node.version')));
      },
    );

    test('when every leaf carries the field the fallback arms are omitted', () {
      final subs = <ZorphyNodeIr>[];
      final root = _node(
        r'$Pair',
        concreteLeaf: false,
        directSubTypes: subs,
        fields: [_fld('id', 'String')],
      );
      subs
        ..add(
          _node(r'$Left', superTypes: [root], fields: [_fld('tag', 'String')]),
        )
        ..add(
          _node(r'$Right', superTypes: [root], fields: [_fld('tag', 'String')]),
        );
      final code = _render([root, ...subs]);
      expect(code, contains("'/tag' => ZorphyLens<Pair, Object?>("));
      expect(code, isNot(contains('_ => null }')));
      expect(code, isNot(contains('_ => root }')));
    });

    test('a covariant redeclaration casts per subtype as declared there', () {
      final subs = <ZorphyNodeIr>[];
      final root = _node(r'$Cov', concreteLeaf: false, directSubTypes: subs);
      subs
        ..add(
          _node(
            r'$Fast',
            superTypes: [root],
            fields: [_fld('status', 'String')],
          ),
        )
        ..add(
          _node(r'$Slow', superTypes: [root], fields: [_fld('status', 'int')]),
        );
      final code = _render([root, ...subs]);
      expect(
        code,
        contains('Fast _node => _node.copyWith(status: value as String)'),
      );
      expect(
        code,
        contains('Slow _node => _node.copyWith(status: value as int)'),
      );
    });

    test('a descendant through an abstract intermediate is collected too', () {
      final subs = <ZorphyNodeIr>[];
      final root = _node(r'$Tree', concreteLeaf: false, directSubTypes: subs);
      final inner = <ZorphyNodeIr>[];
      subs.add(
        _node(
          r'$Branch',
          concreteLeaf: false,
          superTypes: [root],
          directSubTypes: inner,
        ),
      );
      inner.add(
        _node(
          r'$Twig',
          superTypes: [subs.first],
          fields: [_fld('leafOnly', 'String')],
        ),
      );
      final code = _render([root, ...subs, ...inner]);
      expect(code, contains("'/leafOnly' => ZorphyLens<Tree, Object?>("));
      expect(code, contains('Twig _node => _node.leafOnly'));
    });
  });

  group('arm text and lookup pins (sweep 2)', () {
    test('the nested arm and the subtype-only arm carry the exact pointer '
        'path — the leading slash is part of the contract', () {
      final subs = <ZorphyNodeIr>[];
      final root = _node(r'$Hub', concreteLeaf: false, directSubTypes: subs);
      subs
        ..add(
          _node(
            r'$Tagged',
            superTypes: [root],
            fields: [_fld('tag', 'String')],
          ),
        )
        ..add(_node(r'$Plain', superTypes: [root]));
      final address = _node(r'$Addr', fields: [_fld('street', 'String')]);
      final order = _node(
        r'$Waybill',
        fields: [_fld('id', 'String'), _fld('ship', 'Addr')],
      );
      final code = _render([root, ...subs, address, order]);
      expect(
        code,
        contains("'/tag' => ZorphyLens<Hub, Object?>(path: '/tag', "),
        reason: 'the subtype-only arm spells path with a leading slash',
      );
      expect(
        code,
        contains("ZorphyLens<Waybill, Addr>(path: '/ship', "),
        reason: 'the nested-delegation arm spells path with a leading slash',
      );
    });

    test('a nested body stays brace-balanced (both closing braces of the '
        'descent block are emitted)', () {
      final address = _node(r'$Addr2', fields: [_fld('street', 'String')]);
      final order = _node(r'$Waybill2', fields: [_fld('ship', 'Addr2')]);
      final code = _render([address, order]);
      final opens = '{'.allMatches(code).length;
      final closes = '}'.allMatches(code).length;
      expect(code, contains('.then(nested);'));
      expect(opens, closes);
    });

    test('a `?` baked into the type string stays a leaf — only an exact clean '
        'name is a descent target', () {
      // Hand-built IR may spell nullability in the TYPE text while leaving
      // `isNullable` unset. A `?`-suffixed spelling never equals a node's
      // `cleanName`, so the resolver-name lookup alone refuses the descent —
      // the field stays an addressable leaf like any nullable composed field.
      final address = _node(r'$Addr3', fields: [_fld('street', 'String')]);
      final order = _node(r'$Waybill3', fields: [_fld('ship', 'Addr3?')]);
      final code = _render([address, order]);
      expect(code, isNot(contains("if (pointer.startsWith('/ship/')) {")));
      expect(code, isNot(contains('Addr3.resolvePath(remainder)')));
      expect(code, contains("'/ship' => ZorphyLens<Waybill3, Object?>("));
    });

    test('a type carrying only a comma is not a descent target', () {
      // `_nestedTarget` refuses ANY '<' or ',' — a bare `Wacky,` class name
      // that happens to contain a comma must not descend either.
      final wacky = _node(r'$Wacky,', fields: [_fld('v', 'int')]);
      final holder = _node(r'$HolderY', fields: [_fld('w', 'Wacky,')]);
      final code = _render([wacky, holder]);
      expect(code, isNot(contains("'/w/'")));
      expect(code, isNot(contains('Wacky, .resolvePath')));
      expect(code, isNot(contains('resolvePath(remainder)')));
    });

    test('a non-root leaf resolves through its own copyWith, not the root '
        'dispatch switch', () {
      // `rootFor` misses `$B` (only the sealed root is in `roots`), so the
      // `_nodeByName` fallback must find B itself — returning the first
      // MISMATCH would hand back A and emit A's per-leaf dispatch instead.
      final subs = <ZorphyNodeIr>[];
      final a = _node(r'$A', concreteLeaf: false, directSubTypes: subs);
      final b = _node(r'$B', superTypes: [a], fields: [_fld('beta', 'String')]);
      final c = _node(r'$C', superTypes: [a]);
      subs
        ..add(b)
        ..add(c);
      final ir = PolymorphicIr(
        nodes: {
          for (final n in [a, b, c]) n.qualifiedName: n,
        },
        roots: [a],
        diagnostics: const [],
      );
      final methods = JsonPointerEmitter(ir).resolvePathMethods();
      expect(methods.keys, contains(r'$B'));
      final code = ZorphyEmitter().emitSpecs([methods[r'$B']!]);
      expect(code, contains('root.copyWith(beta: value as String)'));
      expect(code, isNot(contains('switch (root)')));
    });
  });
}
