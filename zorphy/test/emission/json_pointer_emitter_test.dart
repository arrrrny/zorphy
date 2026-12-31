// Paired test for zorphy/lib/src/emission/json_pointer_emitter.dart: the
// subtype read/write fallbacks and the rebuild wildcard.
//
// The locality-dependent cases pass `localQualNames` explicitly — the PR did
// not previously, so the open-parent fallback had no direct emitter assertion
// (review finding #1391): a cross-library descendant must keep a write
// fallback (the part cannot rebuild a receiver it cannot name), while a
// fully-local hierarchy stays an exhaustive switch with no fallback.

import 'dart:io';

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

/// As [_fld] but with an explicit wire name (`@ZorphyField(wireName:)`),
/// which the JSON-Pointer emitter must treat as the pointer segment, not
/// [name] (arrrrny/zorphy#1553).
ZorphyFieldIr _fldW(String name, String type, {String? wireName}) =>
    ZorphyFieldIr(name: name, type: type, wireName: wireName);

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

/// Renders a STANDALONE, executable library for [ir]: stub `Doc`/`Address`
/// leaf entities carrying the EMITTER's own pointer constants ([pointerConstFields])
/// and [resolvePath] methods, plus a `main` that resolves a nested aliased
/// pointer end to end. Executing it proves the emitted resolver really resolves
/// (not just that the text looks right) — arrrrny/zorphy#1553.
String _executableSource(
  PolymorphicIr ir,
  ZorphyNodeIr doc,
  ZorphyNodeIr address,
) {
  final emitter = JsonPointerEmitter(ir);
  final consts = emitter.pointerConstFields();
  final methods = emitter.resolvePathMethods();
  final docKey = doc.qualifiedName;
  final addressKey = address.qualifiedName;

  Class entity(String cleanName, List<(String, String)> fields, String key) {
    final clazz = Class((cl) {
      cl.name = cleanName;
      for (final f in fields) {
        cl.fields.add(
          Field((fd) {
            fd
              ..name = f.$1
              ..type = refer(f.$2)
              ..modifier = FieldModifier.final$;
          }),
        );
      }
      // The emitter's own pointer constants (name + escaped value).
      for (final f in consts[key] ?? const <Field>[]) {
        cl.fields.add(f);
      }
      cl.constructors.add(
        Constructor((kc) {
          kc.requiredParameters.addAll([
            for (final f in fields)
              Parameter((p) {
                p
                  ..name = f.$1
                  ..type = refer(f.$2)
                  ..toThis = true;
              }),
          ]);
        }),
      );
      cl.methods.add(
        Method((m) {
          m
            ..name = 'copyWith'
            ..returns = refer(cleanName)
            ..optionalParameters.addAll([
              for (final f in fields)
                Parameter((p) {
                  p
                    ..name = f.$1
                    ..type = refer('${f.$2}?')
                    ..named = true;
                }),
            ])
            ..body = Code(
              'return $cleanName('
              '${fields.map((f) => '${f.$1} ?? this.${f.$1}').join(', ')});',
            );
        }),
      );
      cl.methods.add(methods[key]!);
    });
    return clazz;
  }

  final lib = Library((l) {
    l.directives.add(
      Directive.import('package:zorphy/zorphy.dart'),
    ); // ZorphyLens
    l.body.add(entity('Address', [('street', 'String')], addressKey));
    l.body.add(entity('Doc', [('id', 'String'), ('addr', 'Address')], docKey));
    l.body.add(
      Method((m) {
        m
          ..name = 'main'
          ..body = Code('''
            final doc = Doc('x', Address('s'));
            final lens = Doc.resolvePath('/shipping_address/street');
            if (lens == null) {
              print('RESULT_NULL');
            } else {
              final got = lens.get(doc);
              final setDoc = lens.set(doc, 't');
              if (got == 's' && setDoc.addr.street == 't') {
                print('BEHAVIOR_OK');
              } else {
                print('BEHAVIOR_FAIL got=' + got.toString() + ' setStreet=' + setDoc.addr.street);
              }
            }
          ''');
      }),
    );
  });
  return ZorphyEmitter().emitSpecs([lib]);
}

/// The package root (the directory holding `pubspec.yaml` +
/// `.dart_tool/package_config.json`), found from the working directory and
/// walking up — so a generated scratch file placed there still resolves
/// `package:zorphy` when it is run.
String _packageRoot() {
  var dir = Directory.current;
  while (dir.existsSync()) {
    if (File('${dir.path}/pubspec.yaml').existsSync() &&
        File('${dir.path}/.dart_tool/package_config.json').existsSync()) {
      return dir.path;
    }
    if (dir.parent.path == dir.path) break;
    dir = dir.parent;
  }
  throw StateError(
    'could not locate the package root from ${Directory.current}',
  );
}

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

  test('nested delegation matches the aliased wireName, not the field name (#1553)', () {
    final address = _node(r'$Address', fields: [_fld('street', 'String')]);
    final doc = _node(
      r'$Doc',
      fields: [
        _fld('id', 'String'),
        _fldW('addr', 'Address', wireName: 'shipping_address'),
      ],
    );
    final code = _render(_ir([doc, address]));

    // The bug: the emitted startsWith used the Dart field name `/addr/`, so
    // `/shipping_address/street` fell through to `_ => null`. It must use the
    // wire name (the same segment the pointer constant carries).
    expect(code, contains("pointer.startsWith('/shipping_address/')"));
    expect(code, isNot(contains("pointer.startsWith('/addr/')")));
  });

  test(
    'nested delegation escapes a wireName with / and ~ per RFC 6901 (#1553)',
    () {
      final address = _node(r'$Address', fields: [_fld('street', 'String')]);
      final doc = _node(
        r'$Doc',
        fields: [_fldW('addr', 'Address', wireName: 'a/b~c')],
      );
      final ir = _ir([doc, address]);
      final code = _render(ir);

      // RFC 6901: `~` -> `~0`, `/` -> `~1`, so the delegation matches the
      // escaped pointer segment instead of the raw wire name.
      expect(code, contains("pointer.startsWith('/a~1b~0c/')"));
      expect(code, isNot(contains("pointer.startsWith('/addr/')")));

      // The pointer constant must be escaped too, so the lens `path:` and the
      // switch arm agree with the escaped delegation.
      final consts = JsonPointerEmitter(ir).pointerConstFields();
      final docConsts = consts[doc.qualifiedName]!;
      final addrConst = docConsts.firstWhere((f) => f.name == 'addrPointer');
      final constSource = ZorphyEmitter().emitSpecs([
        Class((c) {
          c.name = '_ConstProbe';
          c.fields.addAll([addrConst]);
        }),
      ]);
      expect(constSource, contains("addrPointer = '/a~1b~0c'"));
    },
  );

  test('executed: resolvePath resolves an aliased nested wireName end to end (#1553)', () {
    final address = _node(r'$Address', fields: [_fld('street', 'String')]);
    final doc = _node(
      r'$Doc',
      fields: [
        _fld('id', 'String'),
        _fldW('addr', 'Address', wireName: 'shipping_address'),
      ],
    );
    final source = _executableSource(_ir([doc, address]), doc, address);

    // Compile the generated library once per content hash to a standalone AOT
    // exe (it imports package:zorphy for ZorphyLens, so the source lives in the
    // package), then run the exe — fast on repeats, one compile per change.
    final pkgRoot = _packageRoot();
    final hash = _djb2(source);
    final src = File('$pkgRoot/.tmp_1553_behavior_$hash.dart');
    final exe = File('/tmp/zorphy1553_behavior_$hash.exe');
    src.writeAsStringSync(source);
    try {
      if (!exe.existsSync()) {
        final built = Process.runSync(Platform.resolvedExecutable, [
          'compile',
          'exe',
          src.path,
          '-o',
          exe.path,
        ]);
        expect(
          built.exitCode,
          0,
          reason:
              'generated resolver failed to compile:\n${built.stdout}\n'
              '${built.stderr}',
        );
      }
      final result = Process.runSync(exe.path, []);
      expect(
        result.exitCode,
        0,
        reason:
            'generated resolver failed to run:\n${result.stdout}\n'
            '${result.stderr}',
      );
      expect(result.stdout, contains('BEHAVIOR_OK'));
      expect(result.stdout, isNot(contains('RESULT_NULL')));
    } finally {
      src.deleteSync();
    }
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

/// djb2 string hash — a stable, dependency-free key for caching the compiled
/// exe by generated-source content.
int _djb2(String s) {
  var h = 5381;
  for (final c in s.codeUnits) {
    h = (((h << 5) + h) + c) & 0x7fffffff;
  }
  return h;
}
