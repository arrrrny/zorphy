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
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool? sealedRoot,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: '$lib#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: sealedRoot ?? !concreteLeaf,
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
                    ..type = refer(f.$2.endsWith('?') ? f.$2 : '${f.$2}?')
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

/// Renders a STANDALONE, executable library for [ir] where [root] carries one
/// nullable nested field [rootFieldName] of the [child] node's type, stubbing
/// both classes with the emitter's own pointer constants and resolvePath
/// methods and a main that exercises the nested pointer three ways: through a
/// non-null parent (get/set round-trip keeps siblings), through a null parent
/// (safe-null: the lens answers null and a write is a no-op), and an unknown
/// nested pointer (null). arrrrny/zorphy#1755.
String _nullableNestedExecutableSource(
  PolymorphicIr ir, {
  required ZorphyNodeIr root,
  required ZorphyNodeIr child,
  required String rootFieldName,
  required String childPointer, // e.g. '/evidence/head'
  required String unknownPointer, // e.g. '/evidence/nope'
}) {
  final emitter = JsonPointerEmitter(ir);
  final consts = emitter.pointerConstFields();
  final methods = emitter.resolvePathMethods();
  final rootKey = root.qualifiedName;
  final childKey = child.qualifiedName;
  final rootClean = root.cleanName;
  final childClean = child.cleanName;
  final rootFields = <(String, String)>[
    for (final f in root.fields) (f.name, f.type),
  ];
  final childFields = <(String, String)>[
    for (final f in child.fields) (f.name, f.type),
  ];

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
                    ..type = refer(f.$2.endsWith('?') ? f.$2 : '${f.$2}?')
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
    l.directives.add(Directive.import('package:zorphy/zorphy.dart'));
    l.body.add(entity(childClean, childFields, childKey));
    l.body.add(entity(rootClean, rootFields, rootKey));
    l.body.add(
      Method((m) {
        m
          ..name = 'main'
          ..body = Code('''
            final root = $rootClean('x', $childClean('h', 's'));
            final lens = $rootClean.resolvePath('$childPointer');
            if (lens == null) {
              print('RESULT_NULL');
            } else if (lens.path != '$childPointer' ||
                lens.get(root) != 'h' ||
                lens.set(root, 'h2').$rootFieldName!.head != 'h2' ||
                lens.set(root, 'h2').id != 'x') {
              print('BEHAVIOR_FAIL');
            } else {
              print('BEHAVIOR_OK');
              // A null leaf write through a non-null parent is a no-op (the flat
              // /evidence pointer is how a nullable field is cleared) — kills a
              // survivor that drops the null-value guard and throws in the child.
              final nullValue = lens.set(root, null);
              print(
                identical(root, nullValue)
                    ? 'NULLVALUE_OK'
                    : 'NULLVALUE_SET_CHANGED',
              );
            }
            final nullParent = $rootClean('x', null);
            final nullLens = $rootClean.resolvePath('$childPointer');
            if (nullLens == null) {
              print('RESULT_NULL_NULLPARENT');
            } else if (nullLens.get(nullParent) != null) {
              print('NULLPARENT_GET_NOT_NULL');
            } else if (!identical(
              nullLens.set(nullParent, 'a'),
              nullParent,
            )) {
              print('NULLPARENT_SET_CHANGED');
            } else {
              print('NULLPARENT_OK');
            }
            if ($rootClean.resolvePath('$unknownPointer') != null) {
              print('UNKNOWN_NOT_NULL');
            } else {
              print('UNKNOWN_NULL_OK');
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

  test(
    'a nullable nested object is a descent head with a null-safe arm (#1755)',
    () {
      final evidence = _node(
        r'$Evidence',
        fields: [_fld('head', 'String'), _fld('scope', 'String')],
      );
      final decision = _node(
        r'$Decision',
        fields: [_fld('id', 'String'), _fld('evidence', 'Evidence?')],
      );
      final ir = _ir([decision, evidence]);

      // The emitted resolver delegates /evidence/... to the child resolver
      // instead of stopping at the flat /evidence leaf.
      final code = _render(ir);
      expect(code, contains("pointer.startsWith('/evidence/')"));
      expect(code, contains('Evidence.resolvePath(remainder)'));

      // Executed: the nested pointer resolves through a non-null parent, is
      // null-safe through a null parent, and an unknown nested pointer is null.
      final source = _nullableNestedExecutableSource(
        ir,
        root: decision,
        child: evidence,
        rootFieldName: 'evidence',
        childPointer: '/evidence/head',
        unknownPointer: '/evidence/nope',
      );
      final pkgRoot = _packageRoot();
      final hash = _djb2(source);
      final src = File('$pkgRoot/.tmp_1755_behavior_$hash.dart');
      final exe = File('/tmp/zorphy1755_behavior_$hash.exe');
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
        expect(result.stdout, contains('NULLPARENT_OK'));
        expect(result.stdout, isNot(contains('NULLPARENT_GET_NOT_NULL')));
        expect(result.stdout, isNot(contains('NULLPARENT_SET_CHANGED')));
        expect(result.stdout, contains('UNKNOWN_NULL_OK'));
        expect(result.stdout, isNot(contains('UNKNOWN_NOT_NULL')));
        expect(result.stdout, contains('NULLVALUE_OK'));
        expect(result.stdout, isNot(contains('NULLVALUE_SET_CHANGED')));
      } finally {
        src.deleteSync();
      }
    },
  );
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

  // #1670 — mutation-survivor killers for the JSON-pointer emitter. Each test
  // pins an emitted shape that a cheap-rung mutant would change, so a re-sweep
  // goes green instead of reporting survivors. Ported from the #1599 kill
  // tests (arrrrny/zorphy#1599), which were never merged to master; adapted to
  // this file's `_node` helper (`archetype`/`sealedRoot` params).
  group('#1670 — json-pointer emitter mutation survivors', () {
    test('a subtype-only field gets a pointer constant declared for its owner', () {
      // allocatePointerConstNames(memberNames, fieldNames, className): swapping
      // the two key sets (mutant at the pointerConstFields call site) drops the
      // subtype-only key `extra` from the owner's constant map.
      final s = _node(r'$S', fields: [_fld('extra', 'String')]);
      final r = _node(
        r'$R',
        concreteLeaf: false,
        directSubTypes: [s],
        allConcreteLeaves: [s],
        fields: [_fld('id', 'String')],
      );
      final ep = JsonPointerEmitter(_ir([r]));
      final ownerConsts = ep.pointerConstNames()['test.dart#${r'$R'}']!;
      expect(ownerConsts['extra'], 'extraPointer');
      expect(ownerConsts['id'], 'idPointer');
    });

    test('a subtype-only field is referenced by its constant in the resolver', () {
      // The _constNames call site swaps the key sets (mutant), so the resolver
      // emits a null arm key for the subtype-only field instead of extraPointer.
      final s = _node(r'$S', fields: [_fld('extra', 'String')]);
      final r = _node(
        r'$R',
        concreteLeaf: false,
        directSubTypes: [s],
        allConcreteLeaves: [s],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([r]));
      expect(code, contains('extraPointer => ZorphyLens<R, Object?>'));
    });

    test('a nested field emits an RFC 6901 /field/ descent head', () {
      // The nested delegation head is the string '/<field>/'; the arithmetic
      // mutants rewrite it to '*<field>/' or '/<field>*'.
      final inner = _node(r'$Inner', fields: [_fld('v', 'String')]);
      final outer = _node(
        r'$Outer',
        fields: [_fld('inner', 'Inner')],
        directSubTypes: const [],
        allConcreteLeaves: const [],
      );
      final code = _render(_ir([outer, inner]));
      expect(code, contains('/inner/'));
    });

    test('a non-intent intermediate does not unseal the dispatch (no read fallback)', () {
      // _hasUnsealedDispatch must stay false for a non-intent, non-leaf,
      // non-sealed-root node; the ==/!=/&& mutants and the negation mutants
      // flip it true and inject a read fallback.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: false,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      // mid's own read (node-side mutants) and root's read through the child
      // loop (child-side mutants) must stay exhaustive for the covered field:
      // no read closure may carry a `_ => null` fallback after its last arm.
      expect(code, contains('L1 _node => _node.tag'));
      expect(
        code,
        isNot(contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null'))),
        reason: 'a non-intent intermediate must not unseal the dispatch',
      );
    });

    test('an intent non-leaf non-sealed-root intermediate unseals the dispatch', () {
      // The intent case must keep the read fallback; the ==/!=/&& negation
      // mutants drop it.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: false,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(
        code,
        contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null')),
        reason:
            'an intent non-leaf non-sealed-root node must unseal the dispatch',
      );
    });

    test('an intent non-leaf non-sealed-root root unseals its own dispatch (node loop)', () {
      // The intent node as the IR root: its own read is driven by the node
      // loop, and its entity-leaf children mean the child loop adds nothing,
      // so dropping the node-loop condition drops the fallback.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        sealedRoot: false,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(
        code,
        contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null')),
        reason: 'an intent non-leaf non-sealed-root root must unseal its own dispatch',
      );
    });

    test('an intent non-leaf non-sealed-root child unseals the parent (child loop)', () {
      // The child carries the same fields as its leaves (no subtype-only field
      // of its own), so its own read has no fallback to mask the child loop;
      // the parent's covered read is driven solely by the child loop.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: false,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(
        code,
        contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null')),
        reason:
            'an intent non-leaf non-sealed-root child must unseal the parent',
      );
    });

    test('an intent sealed root is not an unsealed dispatch (no read fallback)', () {
      // A sealed root that is intent is not an unsealed dispatch; the inverted
      // inner-condition mutants wrongly add a fallback.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        sealedRoot: true,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('L1 _node => _node.tag'));
      expect(
        code,
        isNot(contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null'))),
        reason: 'an intent sealed root is not an unsealed dispatch',
      );
    });

    test(
      'a clean covered hierarchy has no read fallback (wildcard predicate)',
      () {
        // _needsWildcard must be false when no dispatch is unsealed, no generic
        // leaf is omitted and no parent is open; the ||-negation mutants at the
        // _needsWildcard return flip it true and inject a read fallback.
        final l1 = _node(
          r'$L1',
          fields: [_fld('id', 'String'), _fld('tag', 'String')],
        );
        final l2 = _node(
          r'$L2',
          fields: [_fld('id', 'String'), _fld('tag', 'String')],
        );
        final root = _node(
          r'$Root',
          concreteLeaf: false,
          directSubTypes: [l1, l2],
          allConcreteLeaves: [l1, l2],
          fields: [_fld('id', 'String')],
        );
        final code = _render(_ir([root]));
        expect(code, contains('L1 _node => _node.tag'));
        expect(
          code,
          isNot(contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null'))),
          reason: 'a clean covered hierarchy must not inject a read fallback',
        );
      },
    );

    // The three child-loop mutants (ids 25/31/38) rewrite the redundant
    // direct-child check in `_hasUnsealedDispatch`. The recursive node loop
    // rescues a NON-leaf non-sealed child, so these are only observable when
    // the direct child is a leaf or a sealed node, where the correct check
    // says "not unsealed" but the mutant says "unsealed" and injects a read
    // fallback. Each fixture below is fully covered (the subtype-only field
    // `extra` is carried by every leaf) so the correct output has no
    // `_ => null` fallback; the mutant adds one.

    test('an intent concrete-leaf NON-sealed child does not unseal (id25)', () {
      // Mutant id25: `intent && !(!isConcreteLeaf) &&` treats a concrete-leaf
      // child as unsealed. Correct: a leaf is not an unsealed dispatch.
      final mid = _node(
        r'$Mid',
        archetype: ArchetypeKind.intent,
        sealedRoot: false,
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [mid],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('Mid _node => _node.extra'));
      expect(
        code,
        isNot(contains(RegExp(r'Mid _node => _node\.extra,?\s*_ => null'))),
        reason: 'an intent concrete-leaf non-sealed child must not unseal',
      );
    });

    test('an intent concrete-leaf SEALED child does not unseal (id31)', () {
      // Mutant id31: `intent && (isConcreteLeaf && isSealedRoot)` wrongly
      // unseals a sealed concrete-leaf child.
      final mid = _node(
        r'$Mid',
        archetype: ArchetypeKind.intent,
        sealedRoot: true,
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [mid],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('Mid _node => _node.extra'));
      expect(
        code,
        isNot(contains(RegExp(r'Mid _node => _node\.extra,?\s*_ => null'))),
        reason: 'an intent concrete-leaf sealed child must not unseal',
      );
    });

    test('an intent non-leaf SEALED intermediate does not unseal (id38)', () {
      // Mutant id38: `!isConcreteLeaf && !(!isSealedRoot)` wrongly unseals a
      // sealed non-leaf intermediate with no unsealed descendants.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: true,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('L1 _node => _node.extra'));
      expect(
        code,
        isNot(contains(RegExp(r'L2 _node => _node\.extra,?\s*_ => null'))),
        reason: 'an intent non-leaf sealed intermediate must not unseal',
      );
    });

    test('a subtype-only field not covering every leaf keeps its read fallback (L518)', () {
      // Mutant id6 flips `_coversEveryLeaf`'s `&&` to `||`. For a subtype-only
      // field carried by SOME but not all non-generic leaves, the correct
      // `_coversEveryLeaf` is false, so the subtype read keeps its `_ => null`
      // fallback; the mutant returns true and drops the fallback, emitting a
      // non-exhaustive read. `L2` does not carry `extra`, so coverage is false.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final l2 = _node(r'$L2', fields: [_fld('id', 'String')]);
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('L1 _node => _node.extra'));
      expect(
        code,
        contains(RegExp(r'L1 _node => _node\.extra,?\s*_ => null')),
        reason: 'a subtype-only field not covering every leaf must keep the fallback',
      );
    });
  });

  group('#1599 — JSON pointer boundary: RFC 6901 escaping, empty segments, array indices', () {
    test('a field wireName with ~ and / is emitted RFC 6901-escaped in its pointer', () {
      // RFC 6901: ~ -> ~0 and / -> ~1, with ~ escaped FIRST so the ~ in the
      // inserted ~1 is never re-escaped into ~01.
      final root = _node(
        r'$R',
        fields: [
          ZorphyFieldIr(name: 'alpha', type: 'String', wireName: 'a~b/c'),
          ZorphyFieldIr(name: 'plain', type: 'String'),
        ],
      );
      final ir = _ir([root]);
      final ep = JsonPointerEmitter(ir);
      // Render the resolvePath methods AND the pointer constants: the escaping
      // lives in the constant value, which a methods-only render omits.
      final constFields = <Field>[
        for (final cols in ep.pointerConstFields().values) ...cols,
      ];
      final code = ZorphyEmitter().emitSpecs([
        Class((c) {
          c.name = '_Probe';
          c.methods.addAll(ep.resolvePathMethods().values);
          c.fields.addAll(constFields);
        }),
      ]);
      expect(
        code,
        contains('/a~0b~1c'),
        reason:
            'wireName "a~b/c" must emit the RFC 6901 escaped pointer /a~0b~1c',
      );
      expect(code, contains('/plain'));
    });

    test(
      'a pointer with an empty segment falls through to the null default',
      () {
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
        // The default arm makes unknown / empty-segment pointers answer null
        // rather than a wrong lens, and there is no arm keyed to an empty segment.
        expect(code, contains('_ => null'));
        expect(code, isNot(contains('"" =>')));
      },
    );

    test(
      'a collection field is a whole-field pointer; index paths are not arms',
      () {
        final root = _node(
          r'$Bag',
          fields: [_fld('items', 'List<String>'), _fld('id', 'String')],
        );
        final code = _render(_ir([root]));
        // The list resolves as a whole (/items), not by index: there is no
        // /items/0 or /items/- arm, so an index path falls to the null default.
        expect(code, contains('root.items')); // the list is a whole-field leaf
        expect(
          code,
          isNot(contains("indexOf('/', 1)")),
          reason:
              'a collection is not descended/indexed: /items/0 and /items/- '
              'are not arms and fall through to the null default',
        );
        expect(code, contains('_ => null'));
      },
    );

    test(
      'a negative array index is not an arm; it falls to the null default',
      () {
        final root = _node(
          r'$Bag',
          fields: [_fld('items', 'List<String>'), _fld('id', 'String')],
        );
        final code = _render(_ir([root]));
        // /items/- (and any /items/<index>) must not be an arm: the list is a
        // whole-field pointer, so a negative or numeric index path is not
        // dispatched and falls through to the null default.
        expect(code, isNot(contains('/items/-')));
        expect(code, isNot(contains("'/items/0'")));
        expect(code, contains('root.items')); // the whole-field leaf get
        expect(code, contains('_ => null'));
      },
    );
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
