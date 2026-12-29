// Paired test for lib/src/emission/polymorphic_class_emitter/variant_fields.dart:
// the variant field plumbing — the `fromTrusted` constructors / variant
// factories a polymorphic union emits, with inherited fields included. Exercises
// the private part through the public ArchetypeComposer facade.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _unionSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion()
abstract class $Color {
  factory $Color.red() = $ColorRed;
  factory $Color.blue() = $ColorBlue;
}

class $ColorRed implements $Color {
  const $ColorRed();
}

class $ColorBlue implements $Color {
  final int code;
  const $ColorBlue(this.code);
}
''';

Future<String> _compose(String source) async {
  final root = Directory('test/.pairing_variant_tmp').absolute;
  root.createSync(recursive: true);
  addTearDown(() => root.deleteSync(recursive: true));
  final fixture = root.createTempSync('fixture_');
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

ZorphyNodeIr _leaf(String qualifiedName) => ZorphyNodeIr(
  className: r'$Leaf',
  qualifiedName: qualifiedName,
  cleanName: 'Leaf',
  archetype: ArchetypeKind.value,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'leaf',
  isUnion: true,
  isSyntheticLeaf: true,
);

ZorphyNodeIr _root({
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyVariantFactoryIr> variantFactories = const [],
  List<ZorphyUserMemberIr> userMembers = const [],
  Set<String> variantsWithoutFromTrusted = const {},
}) => ZorphyNodeIr(
  className: r'$Root',
  qualifiedName: r'alpha.dart#$Root',
  cleanName: 'Root',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: false,
  superTypes: const [],
  directSubTypes: directSubTypes,
  allConcreteLeaves: [
    for (final child in directSubTypes)
      if (child.isConcreteLeaf) child,
  ],
  discriminatorKey: 'kind',
  discriminatorValue: 'root',
  isUnion: true,
  variantFactories: variantFactories,
  userMembers: userMembers,
  variantsWithoutFromTrusted: variantsWithoutFromTrusted,
);

const _valueParam = ZorphyUserParamIr(
  name: 'value',
  type: 'String',
  isNamed: false,
  isRequired: true,
  isOptionalPositional: false,
  defaultValue: null,
);

const _forwardedMember = ZorphyUserMemberIr(
  name: 'build',
  isFactory: false,
  returnType: 'String',
  typeParameters: [],
  parameters: [_valueParam],
  bodySource: r'return $Leaf(value).toString();',
  bodyIsLambda: false,
);

const _emitter = PolymorphicClassEmitter();

void main() {
  test('a union emits its variants with fromTrusted factories', () async {
    final out = await _compose(_unionSource);
    // _variantFieldsFor / the variant factories emit a `fromTrusted` factory per
    // concrete variant so a forwarded body can construct it with inherited
    // fields included.
    expect(out, contains('fromTrusted'));
    expect(out, contains('ColorRed'));
    expect(out, contains('ColorBlue'));
  });

  test('a variant factory selects the qualified target over an earlier '
      'same-named foreign leaf (#1447)', () {
    final foreign = _leaf(r'beta.dart#$Leaf');
    final local = _leaf(r'alpha.dart#$Leaf');
    final root = _root(
      directSubTypes: [foreign, local],
      variantFactories: const [
        ZorphyVariantFactoryIr(
          name: 'make',
          variantClassName: r'$Leaf',
          variantQualifiedName: r'alpha.dart#$Leaf',
          parameters: [_valueParam],
          hasDeclaredParameters: true,
        ),
      ],
    );
    final out = _emitter.emit(
      root: root,
      fields: {
        nodeMapKey(root): const [],
        nodeMapKey(local): const [
          PolymorphicField(name: 'local', type: 'String'),
        ],
        nodeMapKey(foreign): const [
          PolymorphicField(name: 'other', type: 'String'),
        ],
      },
    );

    expect(out, contains('Leaf.fromTrusted(local: value)'));
    expect(out, isNot(contains('other: value')));
  });

  test(
    r'a forwarded body retargets $Leaf with the local qualified variant when '
    'a foreign same-named leaf is first (#1447)',
    () {
      final foreign = _leaf(r'beta.dart#$Leaf');
      final local = _leaf(r'alpha.dart#$Leaf');
      final root = _root(
        directSubTypes: [foreign, local],
        variantsWithoutFromTrusted: const {r'alpha.dart#$Leaf'},
        userMembers: const [_forwardedMember],
      );
      final out = _emitter.emit(
        root: root,
        fields: {
          nodeMapKey(root): const [],
          nodeMapKey(local): const [
            PolymorphicField(name: 'local', type: 'String'),
          ],
          nodeMapKey(foreign): const [
            PolymorphicField(name: 'other', type: 'String'),
          ],
        },
      );

      expect(out, contains('Leaf.fromTrusted(local: value)'));
      expect(out, isNot(contains('other: value')));
    },
  );

  test('a hand-built IR whose variant is absent resolves its fields by the '
      'qualified identity key (#1447)', () {
    final root = _root(
      variantsWithoutFromTrusted: const {r'alpha.dart#$Leaf'},
      userMembers: const [_forwardedMember],
    );
    final out = _emitter.emit(
      root: root,
      fields: {
        nodeMapKey(root): const [],
        r'alpha.dart#$Leaf': const [
          PolymorphicField(name: 'local', type: 'String'),
        ],
        r'beta.dart#$Leaf': const [
          PolymorphicField(name: 'other', type: 'String'),
        ],
      },
    );

    expect(out, contains('Leaf.fromTrusted(local: value)'));
    expect(out, isNot(contains('other: value')));
  });
}
