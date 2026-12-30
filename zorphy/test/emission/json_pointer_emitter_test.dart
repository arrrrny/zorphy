// Paired test for zorphy/lib/src/emission/json_pointer_emitter.dart: the
// subtype read/write fallbacks and the rebuild wildcard.
//
// The locality-dependent cases pass `localQualNames` explicitly — the PR did
// not previously, so the open-parent fallback had no direct emitter assertion
// (review finding #1391): a cross-library descendant must keep a write
// fallback (the part cannot rebuild a receiver it cannot name), while a
// fully-local hierarchy stays an exhaustive switch with no fallback.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _node(
  String className, {
  String lib = 'test.dart',
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: '$lib#$className',
  cleanName: concreteTypeName(className),
  archetype: ArchetypeKind.entity,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: const [],
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: const ['id'],
  fields: fields,
  typeParameters: typeParameters,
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

/// Renders with an explicit locality set (this part can only name these
/// leaves), pinning the locality-dependent fallback behaviour.
String _renderWithLocal(PolymorphicIr ir, Set<String> localQualNames) =>
    ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = '_Probe';
        c.methods.addAll(
          JsonPointerEmitter(
            ir,
            localQualNames: localQualNames,
          ).resolvePathMethods().values,
        );
      }),
    ]);

void main() {
  test('a pruned generic leaf keeps the subtype read/write fallbacks', () {
    // `id` is carried only by `Inner`, so the lens dispatches on the subtype;
    // the generic `Gen<T>` is a possible receiver with no arm, so the switch
    // expressions are non-exhaustive without the fallbacks.
    final inner = _node(r'$Inner', fields: [_fld('id', 'String')]);
    final generic = _node(r'$Gen', typeParameters: ['T']);
    final root = _node(
      r'$Hub',
      concreteLeaf: false,
      directSubTypes: [inner, generic],
    );

    final code = _render(_ir([root]));

    expect(code, contains('Inner _node => _node.id'));
    expect(code, contains('_ => null'));
    expect(
      code,
      contains('Inner _node => _node.copyWith(id: value as String)'),
    );
    expect(code, contains('_ => root'));
  });

  test('a fully covered generic-free hierarchy omits the fallbacks', () {
    final click = _node(r'$Click', fields: [_fld('id', 'String')]);
    final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
    final root = _node(
      r'$UiEvent',
      concreteLeaf: false,
      directSubTypes: [click, hover],
      allConcreteLeaves: [click, hover],
      fields: [_fld('id', 'String')],
    );

    final code = _render(_ir([root]));

    expect(
      code,
      contains('Click _node => _node.copyWith(id: value as String)'),
    );
    expect(
      code,
      contains('Hover _node => _node.copyWith(id: value as String)'),
    );
    expect(code, isNot(contains('_ => root')));
  });

  test('a foreign receiver still throws (locality gap retained, #1391)', () {
    // The fix narrows the throw to FOREIGN (locality) omissions; a cross-library
    // receiver this part cannot name must still refuse loudly (not no-op).
    final local = _node(
      r'$Local',
      lib: 'a.dart',
      fields: [_fld('id', 'String')],
    );
    final foreign = _node(
      r'$Foreign',
      lib: 'b.dart',
      fields: [_fld('id', 'String')],
    );
    final root = _node(
      r'$Root',
      concreteLeaf: false,
      directSubTypes: [local, foreign],
      allConcreteLeaves: [local, foreign],
      fields: [_fld('id', 'String')],
    );
    final code = _renderWithLocal(_ir([root]), {
      root.qualifiedName,
      local.qualifiedName,
    });
    expect(code, contains('cannot rebuild a receiver this part cannot name'));
  });

  test('a fully local hierarchy with localQualNames stays exhaustive (no fallback)', () {
    final click = _node(r'$Click', fields: [_fld('id', 'String')]);
    final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
    final root = _node(
      r'$UiEvent',
      concreteLeaf: false,
      directSubTypes: [click, hover],
      allConcreteLeaves: [click, hover],
      fields: [_fld('id', 'String')],
    );

    final code = _renderWithLocal(_ir([root]), {
      click.qualifiedName,
      hover.qualifiedName,
    });

    // Every leaf is local and the switch is exhaustive: no write-fallback arm
    // (`_ => root` / `_ => throw`) is emitted, so a write dispatches to the
    // exact leaf. The pointer switch's own `_ => null` default is not a write
    // fallback and is expected (review finding #1391).
    expect(code, isNot(contains('_ => root')));
    expect(code, isNot(contains('_ => throw')));
  });

  test('a cross-library descendant keeps a write fallback when localQualNames is set', () {
    // The root is local; one leaf is foreign (another library). A visible-field
    // write must not silently return the foreign receiver unchanged — the part
    // emits a fallback that refuses to rebuild what it cannot name
    // (review finding #1391: no silent data loss).
    final square = _node(r'$Square', fields: [_fld('color', 'String')]);
    final circle = _node(
      r'$Circle',
      fields: [_fld('color', 'String')],
      lib: 'other.dart',
    );
    final root = _node(
      r'$Shape',
      concreteLeaf: false,
      directSubTypes: [square, circle],
      allConcreteLeaves: [square, circle],
      fields: [_fld('color', 'String')],
    );

    final code = _renderWithLocal(_ir([root]), {square.qualifiedName});

    // The foreign leaf has no arm in this part, so the write has a fallback
    // that throws instead of silently no-op'ing.
    expect(code, contains('throw StateError'));
  });

  test('a covariant-narrowed field casts each arm to the leaf declaration', () {
    // `Dog` narrows the inherited nullable `pet` from `Animal?` to `Dog?`, so
    // the `Dog` arm's `copyWith` takes `Dog?` while the lens value is
    // `Object?`: the arm needs its own cast, not the root's (arrrrny/zorphy#1239).
    final dog = _node(r'$Dog', fields: [_fld('pet', 'Dog?')]);
    final root = _node(
      r'$Animal',
      concreteLeaf: false,
      directSubTypes: [dog],
      allConcreteLeaves: [dog],
      fields: [_fld('pet', 'Animal?')],
    );

    final code = _render(_ir([root]));

    expect(code, contains('Dog _node => _node.copyWith(pet: value as Dog?)'));
    expect(code, isNot(contains('value as Animal?')));
  });

  // Regression for arrrrny/zorphy#1552: pointerConstFields emitted the
  // wireName verbatim, so a field wireName containing '/' or '~' produced a
  // pointer constant that collided with nested pointers and broke the RFC 6901
  // round-trip. Both constants and the resolver coupling are asserted here:
  // the same constant name must be declared with the escaped value AND used as
  // the switch arm key and the lens path, so an escaped pointer '/a~1b' matches.
  test(
    'pointerConstFields RFC-6901-escapes wireNames with / and ~ (#1552)',
    () {
      final node = _node(
        r'$Ev',
        fields: [
          ZorphyFieldIr(name: 'plain', type: 'String'),
          ZorphyFieldIr(name: 'slash', type: 'String', wireName: 'a/b'),
          ZorphyFieldIr(name: 'tilde', type: 'String', wireName: 'c~d'),
        ],
      );

      final emitter = JsonPointerEmitter(_ir([node]));
      final joined = ZorphyEmitter().emitSpecs([
        Class((c) {
          c.name = '_Probe';
          c.fields.addAll(emitter.pointerConstFields().values.expand((l) => l));
        }),
      ]);

      expect(joined, contains("'/a~1b'"));
      expect(joined, contains("'/c~0d'"));
      // An unescaped field name is emitted unchanged.
      expect(joined, contains("'/plain'"));
    },
  );

  test('resolvePath round-trips escaped pointers via the same constants (#1552)', () {
    final node = _node(
      r'$Ev',
      fields: [ZorphyFieldIr(name: 'slash', type: 'String', wireName: 'a/b')],
    );
    final emitter = JsonPointerEmitter(_ir([node]));

    // Render the constants and the resolver in ONE class, mirroring production:
    // the arm key and the lens path must be the constant whose value is
    // escaped, so the generated resolver matches an escaped pointer.
    final code = ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = '_Probe';
        c.fields.addAll(emitter.pointerConstFields().values.expand((l) => l));
        c.methods.addAll(emitter.resolvePathMethods().values);
      }),
    ]);

    final match = RegExp(r"static const String (\w+Pointer) = '/a~1b';")
        .firstMatch(code);
    expect(match, isNotNull, reason: 'escaped constant missing:\n$code');
    final name = match!.group(1)!;
    expect(code, contains('$name => ZorphyLens'), reason: 'arm key:\n$code');
    expect(code, contains('path: $name'), reason: 'lens path:\n$code');
    // The unescaped pointer must never be emitted as a pointer literal.
    expect(code, isNot(contains("'/a/b'")));
  });
}
