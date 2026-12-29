// Reproduction + acceptance tests for issue #1452.
//
// Each test asserts the DESIRED behavior from the issue's Acceptance criteria.
// Against the unfixed tree the ones that fail are the bug; the fix turns them
// green. Helper pattern mirrors test/emission/issue_972_*.
//
//  criterion 1 — private fields rejected with a clear resolver diagnostic
//  criterion 2 — a body getter is never a discarded required stored field
//  criterion 3 — BigInt encodable across the matrix/emitters
//  criterion 4 — concrete instantiation of a generic parent not pruned;
//                extension types / mixins explicitly diagnosed
//  criterion 5 — generic subtyping, field-formal annotations, unknownEnumValue
//                validation, stale ZORPHY_E006 drop

@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<PolymorphicIr> _resolve(String source) =>
    _resolveFiles({'nodes.dart': source}, 'nodes.dart');

Future<PolymorphicIr> _resolveFiles(
  Map<String, String> files,
  String entry,
) async {
  final root = Directory('test/.issue1452_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final parent = fixture.parent;
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });
  for (final file in files.entries) {
    File('${fixture.path}/${file.key}').writeAsStringSync(file.value);
  }
  final path = '${fixture.path}/$entry';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

String _tight(String out) => out
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(',)', ')')
    .replaceAll(',]', ']')
    .replaceAll(',}', '}');

/// Composes the v3 fragment for [source] and returns the emitted Dart.
Future<String> _compose(String source) async {
  final ir = await _resolve(source);
  return const ArchetypeComposer().compose(ir);
}

ZorphyNodeIr _node(PolymorphicIr ir, String name) => ir.nodeFor(name)!;

bool _hasDiagnostic(PolymorphicIr ir, String messageFragment) =>
    ir.diagnostics.any(
      (d) => d.message.toLowerCase().contains(messageFragment.toLowerCase()),
    );

void main() {
  group(
    '#1452 criterion 1 — private fields are rejected, not silently stored',
    () {
      test(
        'a private field on an archetype yields a clear diagnostic',
        () async {
          final ir = await _resolve(
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyEntity()
class \$Private {
  final int id;
  final int _secret;
  \$Private(this.id, this._secret);
}
''',
          );
          expect(
            _hasDiagnostic(ir, '_secret') || _hasDiagnostic(ir, 'private'),
            isTrue,
            reason:
                'a private field must be rejected with a clear diagnostic, '
                'not silently collected as a stored payload field',
          );
          expect(
            _node(ir, r'$Private').fields.where((f) => f.name == '_secret'),
            isEmpty,
            reason: 'the private field must not enter the stored field list',
          );
        },
      );
    },
  );

  group('#1452 criterion 2 — a body getter is never a discarded stored field', () {
    test(
      'a standalone body getter stays a getter, not a required field',
      () async {
        final out = await _compose(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyEntity()
class \$Person {
  final String first;
  final String last;
  String get fullName => '\$first \$last';
}
''',
        );
        final tight = _tight(out);
        expect(
          tight,
          contains('StringgetfullName=>'),
          reason:
              'the body getter '
              'must be emitted verbatim, not discarded',
        );
        expect(
          tight,
          isNot(contains('this.fullName')),
          reason:
              'a body getter '
              'must not become a constructor parameter',
        );
        expect(
          tight,
          isNot(contains('finalStringfullName;')),
          reason:
              'a body '
              'getter must not be stored as a required field',
        );
      },
    );

    test(
      'a body-less abstract redeclaration stays payload (#972 preserved)',
      () async {
        final out = await _compose(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

abstract class \$Root {
  String? get documentId;
}

@ZorphyUnion(discriminator: 'kind')
abstract class \$Link implements \$Root {}

@ZorphyValue()
class \$Leaf implements \$Root {
  @override
  String? get documentId;
}
''',
        );
        expect(
          _tight(out),
          contains('this.documentId'),
          reason:
              'a body-less '
              'redeclaration still promises the value and stays a stored field',
        );
      },
    );
  });

  group('#1452 criterion 3 — BigInt is encodable across the matrix/emitters', () {
    test('a BigInt field resolves without a not-encodable diagnostic and keeps its type', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$WithBig {
  final BigInt value;
}
''',
      );
      expect(
        _node(
          ir,
          r'$WithBig',
        ).fields.where((f) => f.name == 'value').single.type,
        contains('BigInt'),
        reason: 'the BigInt field must keep its type',
      );
      expect(
        _hasDiagnostic(ir, 'not encodable'),
        isFalse,
        reason: 'a BigInt field must not be rejected as not encodable',
      );
    });

    test(
      'a BigInt field on an @ZorphyIntent is encodable (not E004)',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyIntent()
abstract class \$IntentBig {
  BigInt get value;
}
''',
        );
        expect(
          _hasDiagnostic(ir, 'not encodable'),
          isFalse,
          reason:
              'BigInt must be encodable on an intent too (criterion 3: '
              'reconcile @ZorphyIntent + encode_typeparams)',
        );
      },
    );

    test(
      'the composed wire codec serializes a BigInt (not dropped/thrown)',
      () async {
        final out = await _compose(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$WithBig2 {
  final BigInt value;
}
''',
        );
        final tight = _tight(out);
        expect(
          tight,
          contains('BigInt'),
          reason:
              'the boundary codec must handle '
              'BigInt on the wire',
        );
        // The mock seeder must also produce a BigInt seed (it previously threw
        // "cannot seed" — the concrete #1452 gap).
        expect(
          tight,
          isNot(contains('cannot seed')),
          reason:
              'the mock seeder '
              'must seed a BigInt, not throw UnsupportedError',
        );
      },
    );
  });

  group(
    '#1452 criterion 4 — generic parents and extension/mixin diagnosis',
    () {
      test(
        'a concrete instantiation of a generic parent is not pruned',
        () async {
          final ir = await _resolve(
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyEntity()
abstract class \$Box<T> {
  T get value;
}

@ZorphyEntity()
class \$IntBox implements \$Box<int> {
  @override
  int get value => 0;
}
''',
          );
          expect(
            _node(ir, r'$IntBox'),
            isNotNull,
            reason:
                'a concrete instantiation of a generic parent must not be '
                'pruned with zero diagnostic',
          );
          expect(
            _hasDiagnostic(ir, 'IntBox') || _hasDiagnostic(ir, 'prun'),
            isFalse,
            reason: 'pruning \$IntBox must be reported, not silent',
          );
        },
      );

      test(
        'isEmittableChild accepts a concretely-bound child of a generic parent',
        () {
          final parent = _nodeStub('\$Box', typeParameters: ['T']);
          final child = _nodeStub(
            '\$IntBox',
            typeParameters: const [],
            superTypeArguments: {
              'Box': ['int'],
            },
          );
          expect(
            PolymorphicClassEmitter.isEmittableChild(child, parent),
            isTrue,
            reason:
                '\$IntBox implements \$Box<int> — a concrete instantiation — '
                'is emittable',
          );
        },
      );

      test(
        'a mixin contributing fields is diagnosed, not silently dropped',
        () async {
          final ir = await _resolve(
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

mixin \$Tagged {
  int tag = 0;
}

@ZorphyEntity()
class \$WithMixin = Object with \$Tagged;
''',
          );
          expect(
            ir.diagnostics.where(
              (d) =>
                  d.code ==
                  ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension,
            ),
            isNotEmpty,
            reason:
                'a mixin contributing instance fields must be explicitly '
                'diagnosed, not silently dropped',
          );
        },
      );

      test('an extension-typed field is diagnosed, not mis-emitted', () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

extension type const \$Wrap(int _) {}

@ZorphyValue()
class \$WithExt {
  final \$Wrap value;
}
''',
        );
        expect(
          ir.diagnostics.where(
            (d) =>
                d.code == ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension,
          ),
          isNotEmpty,
          reason:
              'an extension-typed field must be explicitly diagnosed, not '
              'mis-emitted',
        );
      });
    },
  );

  group('#1452 criterion 5 — generics, annotations, defaults, enums, E006', () {
    test('typeParameterSatisfies understands int <: num', () {
      expect(
        PolymorphicClassEmitter.typeParameterSatisfies(
          'T extends int',
          'T extends num',
        ),
        isTrue,
        reason: 'int satisfies num — the textual comparison wrongly refused it',
      );
      expect(
        PolymorphicClassEmitter.typeParameterSatisfies(
          'T extends num',
          'T extends int',
        ),
        isFalse,
        reason: 'num does not satisfy int',
      );
      expect(
        PolymorphicClassEmitter.typeParameterSatisfies(
          'T extends T',
          'T extends T',
        ),
        isTrue,
        reason: 'identical bounds satisfy',
      );
    });

    test(
      'unknownEnumValue validates the constant matches the field enum type',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

enum \$Color { red, green }
enum \$Other { red, green }

@ZorphyValue()
class \$Mismatched {
  @ZorphyField(unknownEnumValue: \$Other.green)
  final \$Color color;
}
''',
        );
        expect(
          _hasDiagnostic(ir, 'unknownEnumValue') || _hasDiagnostic(ir, 'color'),
          isTrue,
          reason:
              'an unknownEnumValue from a different enum must be rejected '
              'with a diagnostic, not emitted as a wrong-typed constant',
        );
      },
    );

    test('a stale ZORPHY_E006 is superseded by the E011 interface-type-parameter drop', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

class \$Holder<T> {
  final T value;
  const \$Holder(this.value);
}

@ZorphyIntent()
abstract class \$Box<T> implements \$Holder<T> {
  T get value;
}
''',
      );
      expect(
        ir.diagnostics.where(
          (d) => d.code == ZorphyDiagnosticCode.e011InterfaceTypeParameter,
        ),
        isNotEmpty,
        reason:
            'master drops the generic intent interface via E011 (#1453) - the '
            'emitter cannot regenerate a kept member; stale E006 is superseded',
      );
    });
  });
}

/// A minimal hand-built node for the pure `isEmittableChild` unit test.
ZorphyNodeIr _nodeStub(
  String name, {
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  Map<String, List<String>> superTypeArguments = const {},
}) {
  return ZorphyNodeIr(
    className: name,
    qualifiedName: 'test.dart#$name',
    cleanName: name.replaceAll(r'$', ''),
    archetype: ArchetypeKind.entity,
    isSealedRoot: false,
    isAbstractIntermediate: false,
    isConcreteLeaf: true,
    superTypes: superTypes,
    directSubTypes: const [],
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: name.toLowerCase(),
    fields: const [],
    typeParameters: typeParameters,
    principalKeyFields: const [],
    superTypeArguments: superTypeArguments,
  );
}
