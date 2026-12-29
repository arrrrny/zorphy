import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/zorphy_cli.dart';

ZorphyNodeIr _node({
  String className = r'$Node',
  String cleanName = 'Node',
  ArchetypeKind archetype = ArchetypeKind.value,
  String discriminatorKey = 'kind',
  String discriminatorValue = 'node',
  List<String> principalKeyFields = const [],
  bool? replaySafe,
  List<ZorphyFieldIr> fields = const [],
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyUserMemberIr> computedGetters = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: cleanName,
  archetype: archetype,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: superTypes,
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: discriminatorKey,
  discriminatorValue: discriminatorValue,
  principalKeyFields: principalKeyFields,
  replaySafe: replaySafe,
  fields: fields,
  typeParameters: typeParameters,
  computedGetters: computedGetters,
);

/// A computed getter — `String? get [name] => null;` — as a node records it.
ZorphyUserMemberIr _computedGetter(String name) => ZorphyUserMemberIr(
  name: name,
  isFactory: false,
  returnType: 'String?',
  typeParameters: const [],
  parameters: const [],
  bodySource: 'null',
  bodyIsLambda: true,
);

void main() {
  group('IR enums', () {
    test('archetype kinds preserve their stable order and names', () {
      expect(ArchetypeKind.values, [
        ArchetypeKind.entity,
        ArchetypeKind.state,
        ArchetypeKind.intent,
        ArchetypeKind.value,
      ]);
      expect(ArchetypeKind.values.map((kind) => kind.name), [
        'entity',
        'state',
        'intent',
        'value',
      ]);
    });

    test('diagnostic codes preserve their stable order and names', () {
      expect(ZorphyDiagnosticCode.values, [
        ZorphyDiagnosticCode.e001MissingPrincipalKey,
        ZorphyDiagnosticCode.e002MixedArchetypes,
        ZorphyDiagnosticCode.e003DuplicateDiscriminator,
        ZorphyDiagnosticCode.e004FieldNotEncodable,
        ZorphyDiagnosticCode.e005DiscriminatorCollision,
        ZorphyDiagnosticCode.e011InterfaceTypeParameter,
        ZorphyDiagnosticCode.e006DuplicateIntentName,
        ZorphyDiagnosticCode.e007InvalidIndex,
        ZorphyDiagnosticCode.e008DuplicateWireKey,
        ZorphyDiagnosticCode.e009InvalidIntentIdentity,
        ZorphyDiagnosticCode.e010RedactedInDigest,
        ZorphyDiagnosticCode.l0MissingDollarPrefix,
        ZorphyDiagnosticCode.l0MissingReplaySafe,
        ZorphyDiagnosticCode.l0MissingPartDirective,
        ZorphyDiagnosticCode.lintNoBoolFlags,
        ZorphyDiagnosticCode.w007LegacyCompositeKeyBase,
        ZorphyDiagnosticCode.w009GenericEntity,
        ZorphyDiagnosticCode.e012UnknownEnumTypeMismatch,
        ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension,
        ZorphyDiagnosticCode.e014PrivateField,
      ]);
      expect(ZorphyDiagnosticCode.values.map((code) => code.name), [
        'e001MissingPrincipalKey',
        'e002MixedArchetypes',
        'e003DuplicateDiscriminator',
        'e004FieldNotEncodable',
        'e005DiscriminatorCollision',
        'e011InterfaceTypeParameter',
        'e006DuplicateIntentName',
        'e007InvalidIndex',
        'e008DuplicateWireKey',
        'e009InvalidIntentIdentity',
        'e010RedactedInDigest',
        'l0MissingDollarPrefix',
        'l0MissingReplaySafe',
        'l0MissingPartDirective',
        'lintNoBoolFlags',
        'w007LegacyCompositeKeyBase',
        'w009GenericEntity',
        'e012UnknownEnumTypeMismatch',
        'e013UnsupportedMixInOrExtension',
        'e014PrivateField',
      ]);
    });
  });

  group('ZorphyDiagnostic', () {
    const codeNames = {
      ZorphyDiagnosticCode.e001MissingPrincipalKey: 'ZORPHY_E001',
      ZorphyDiagnosticCode.e002MixedArchetypes: 'ZORPHY_E002',
      ZorphyDiagnosticCode.e003DuplicateDiscriminator: 'ZORPHY_E003',
      ZorphyDiagnosticCode.e004FieldNotEncodable: 'ZORPHY_E004',
      ZorphyDiagnosticCode.e005DiscriminatorCollision: 'ZORPHY_E005',
      ZorphyDiagnosticCode.e006DuplicateIntentName: 'ZORPHY_E006',
      ZorphyDiagnosticCode.e007InvalidIndex: 'ZORPHY_E007',
      ZorphyDiagnosticCode.e008DuplicateWireKey: 'ZORPHY_E008',
      ZorphyDiagnosticCode.e009InvalidIntentIdentity: 'ZORPHY_E009',
      ZorphyDiagnosticCode.e010RedactedInDigest: 'ZORPHY_E010',
      ZorphyDiagnosticCode.e011InterfaceTypeParameter: 'ZORPHY_E011',
      ZorphyDiagnosticCode.l0MissingDollarPrefix:
          'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
      ZorphyDiagnosticCode.l0MissingReplaySafe: 'ZORPHY_L0_MISSING_REPLAY_SAFE',
      ZorphyDiagnosticCode.l0MissingPartDirective:
          'ZORPHY_L0_MISSING_PART_DIRECTIVE',
      ZorphyDiagnosticCode.lintNoBoolFlags: 'ZORPHY_LINT_NO_BOOL_FLAGS',
    };

    test('maps every code and renders the stable diagnostic string', () {
      for (final entry in codeNames.entries) {
        final diagnostic = ZorphyDiagnostic(
          code: entry.key,
          nodeName: r'$Node',
          message: 'detail',
        );

        expect(diagnostic.code, entry.key);
        expect(diagnostic.nodeName, r'$Node');
        expect(diagnostic.message, 'detail');
        expect(diagnostic.codeName, entry.value);
        expect(diagnostic.isError, isTrue);
        expect(diagnostic.render(), '${entry.value}: \$Node — detail');
        expect(diagnostic.toString(), diagnostic.render());
      }
    });

    test('appends (line:column) only when both are present', () {
      const both = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
        nodeName: r'$Product',
        message: 'detail',
        line: 12,
        column: 7,
      );
      expect(both.render(), r'ZORPHY_E001: $Product — detail (12:7)');

      const lineOnly = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
        nodeName: r'$Product',
        message: 'detail',
        line: 12,
      );
      expect(lineOnly.render(), r'ZORPHY_E001: $Product — detail');

      const columnOnly = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
        nodeName: r'$Product',
        message: 'detail',
        column: 7,
      );
      expect(columnOnly.render(), r'ZORPHY_E001: $Product — detail');
    });

    test('the registry is non-colliding: no two conditions share a wire code '
        '(issue #1453)', () {
      final wireCodes = ZorphyDiagnosticCode.values
          .map((c) => c.codeName)
          .toList();
      expect(
        wireCodes.toSet().length,
        wireCodes.length,
        reason: 'no two diagnostic conditions may share a wire code',
      );
      // The E006 collision is gone: duplicate intent name stays E006, the
      // interface-type-parameter condition is E011.
      expect(
        ZorphyDiagnosticCode.e006DuplicateIntentName.codeName,
        'ZORPHY_E006',
      );
      expect(
        ZorphyDiagnosticCode.e011InterfaceTypeParameter.codeName,
        'ZORPHY_E011',
      );
      // The Layer 0 validator codes are present in the central registry.
      expect(
        ZorphyDiagnosticCode.l0MissingDollarPrefix.codeName,
        'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
      );
      expect(
        ZorphyDiagnosticCode.l0MissingReplaySafe.codeName,
        'ZORPHY_L0_MISSING_REPLAY_SAFE',
      );
      expect(
        ZorphyDiagnosticCode.l0MissingPartDirective.codeName,
        'ZORPHY_L0_MISSING_PART_DIRECTIVE',
      );
      // E* errors and the LINT* warning are in separate namespaces.
      final eCodes = ZorphyDiagnosticCode.values
          .where((c) => c.codeName.startsWith('ZORPHY_E'))
          .map((c) => c.codeName)
          .toSet();
      final lintCodes = ZorphyDiagnosticCode.values
          .where((c) => c.codeName.startsWith('ZORPHY_LINT'))
          .map((c) => c.codeName)
          .toSet();
      expect(eCodes.intersection(lintCodes), isEmpty);
    });
  });

  /// The `[ZORPHY_...]` wire codes present in [findings] messages.
  Set<String> emittedCodes(List<ValidationFinding> findings) => findings
      .map((f) => f.message)
      .where((m) => m.contains('[ZORPHY_'))
      .map((m) {
        final match = RegExp(r'\[(ZORPHY_[A-Z0-9_]+)\]').firstMatch(m);
        return match?.group(1);
      })
      .whereType<String>()
      .toSet();

  /// Validates [libSource] as a minimal project and returns the emitted codes.
  Set<String> codesFor(String libSource) {
    final temp = Directory.systemTemp.createTempSync('zorphy_wcode_');
    try {
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: wcode_probe
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.11.0
  zorphy_annotation: ^3.11.0
dev_dependencies:
  build_runner: ^2.0.0
''');
      Directory('${temp.path}/lib').createSync();
      File('${temp.path}/lib/entities.dart').writeAsStringSync(libSource);
      return emittedCodes(
        ProjectValidator(projectDir: temp.path).validate().findings,
      );
    } finally {
      temp.deleteSync(recursive: true);
    }
  }

  group('W-codes unique and CLI-emitted, not E-aliases (finding on #1453)', () {
    test(
      'the registry carries W007/W009, unique and distinct from the E-aliases',
      () {
        final names = {
          for (final c in ZorphyDiagnosticCode.values) c.codeName: c,
        };
        expect(names.containsKey('ZORPHY_W007'), isTrue);
        expect(names.containsKey('ZORPHY_W009'), isTrue);
        final all = ZorphyDiagnosticCode.values.map((c) => c.codeName).toList();
        expect(
          all.toSet().length,
          all.length,
          reason: 'no two conditions share a wire code',
        );
        expect(names['ZORPHY_W007']!.codeName, isNot('ZORPHY_E007'));
        expect(names['ZORPHY_W009']!.codeName, isNot('ZORPHY_E009'));
      },
    );

    test('the CLI warns W007 for a legacy base and still errors E007 for a bad index', () {
      // stale untyped composite-key base -> W007 warning (not E007).
      // The file needs a Zorphy annotation so the CLI scans it (the legacy-base
      // check only runs on annotated files).
      expect(
        codesFor('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$Dummy {
  int get x;
}

class LegacyBase extends ZorphyEntityBase<Map<String, Object?>> {}
'''),
        contains('ZORPHY_W007'),
      );
      // a real invalid index is still the E007 error
      expect(
        codesFor('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#missing)
abstract class \$BadIndex {
  String get id;
}
'''),
        contains('ZORPHY_E007'),
      );
    });

    test('the CLI warns W009 for a generic entity, not E009', () {
      const generic = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity
abstract class \$GenericEntity<T> {
  String get id;
}
''';
      expect(codesFor(generic), contains('ZORPHY_W009'));
      expect(codesFor(generic), isNot(contains('ZORPHY_E009')));
    });
  });

  group('ZorphyFieldIr', () {
    test('preserves defaults and renders a non-nullable field', () {
      const field = ZorphyFieldIr(name: 'name', type: 'String');

      expect(field.name, 'name');
      expect(field.type, 'String');
      expect(field.isNullable, isFalse);
      expect(field.suppressQuestionMark, isFalse);
      expect(field.isDomainBool, isFalse);
      expect(field.constructorDefault, isNull);
      expect(field.isEnum, isFalse);
      expect(field.enumValues, isEmpty);
      expect(field.enumElementTypes, isEmpty);
      expect(field.emitsQuestionMark, isFalse);
      expect(field.isBool, isFalse);
      expect(field.toString(), 'String name');
    });

    test('renders nullable fields unless the question mark is suppressed', () {
      const nullable = ZorphyFieldIr(
        name: 'name',
        type: 'String',
        isNullable: true,
      );
      const suppressed = ZorphyFieldIr(
        name: 'name',
        type: 'String',
        isNullable: true,
        suppressQuestionMark: true,
      );

      expect(nullable.emitsQuestionMark, isTrue);
      expect(nullable.toString(), 'String? name');
      expect(suppressed.emitsQuestionMark, isFalse);
      expect(suppressed.toString(), 'String name');
    });

    test('preserves domain bool, constructor default, and enum metadata', () {
      const field = ZorphyFieldIr(
        name: 'state',
        type: 'bool',
        isDomainBool: true,
        constructorDefault: 'false',
        isEnum: true,
        enumValues: ['free', 'pro'],
        enumElementTypes: {'Tier'},
      );

      expect(field.isDomainBool, isTrue);
      expect(field.constructorDefault, 'false');
      expect(field.isEnum, isTrue);
      expect(field.enumValues, ['free', 'pro']);
      expect(field.enumElementTypes, {'Tier'});
      expect(field.isBool, isTrue);
      expect(field.toString(), 'bool state');
    });
  });

  group('value IR records', () {
    test('variant factories preserve parameters and declaration metadata', () {
      const parameter = ZorphyUserParamIr(
        name: 'value',
        type: 'String',
        isNamed: true,
        isRequired: true,
        isOptionalPositional: false,
        defaultValue: null,
      );
      const defaults = ZorphyVariantFactoryIr(
        name: 'idle',
        variantClassName: r'$Idle',
      );
      const factory = ZorphyVariantFactoryIr(
        name: 'ready',
        variantClassName: r'$Ready',
        parameters: [parameter],
        hasDeclaredParameters: true,
      );

      expect(defaults.name, 'idle');
      expect(defaults.variantClassName, r'$Idle');
      expect(defaults.parameters, isEmpty);
      expect(defaults.hasDeclaredParameters, isFalse);
      expect(defaults.toString(), 'idle = \$Idle');
      expect(factory.parameters, [parameter]);
      expect(factory.hasDeclaredParameters, isTrue);
      expect(factory.toString(), r'ready = $Ready');
    });

    test('user members preserve signature and body metadata', () {
      const member = ZorphyUserMemberIr(
        name: 'describe',
        isFactory: false,
        returnType: 'String',
        typeParameters: ['T extends Object'],
        parameters: [],
        bodySource: 'value.toString()',
        bodyIsLambda: true,
      );

      expect(member.name, 'describe');
      expect(member.isFactory, isFalse);
      expect(member.returnType, 'String');
      expect(member.typeParameters, ['T extends Object']);
      expect(member.parameters, isEmpty);
      expect(member.bodySource, 'value.toString()');
      expect(member.bodyIsLambda, isTrue);
      expect(member.toString(), 'describe');
    });

    test('user parameters preserve every formal-parameter flag', () {
      const parameter = ZorphyUserParamIr(
        name: 'trace',
        type: 'StackTrace?',
        isNamed: false,
        isRequired: false,
        isOptionalPositional: true,
        defaultValue: 'null',
      );

      expect(parameter.name, 'trace');
      expect(parameter.type, 'StackTrace?');
      expect(parameter.isNamed, isFalse);
      expect(parameter.isRequired, isFalse);
      expect(parameter.isOptionalPositional, isTrue);
      expect(parameter.defaultValue, 'null');
    });
  });

  group('ZorphyNodeIr', () {
    test('preserves constructor defaults and renders its identity', () {
      final node = _node();

      expect(node.className, r'$Node');
      expect(node.cleanName, 'Node');
      expect(node.archetype, ArchetypeKind.value);
      expect(node.isSealedRoot, isFalse);
      expect(node.isAbstractIntermediate, isFalse);
      expect(node.isConcreteLeaf, isTrue);
      expect(node.superTypes, isEmpty);
      expect(node.directSubTypes, isEmpty);
      expect(node.allConcreteLeaves, isEmpty);
      expect(node.discriminatorKey, 'kind');
      expect(node.discriminatorValue, 'node');
      expect(node.qualifiedName, '');
      expect(node.principalKey, isNull);
      expect(node.replaySafe, isNull);
      expect(node.isSyntheticLeaf, isFalse);
      expect(node.isUnion, isFalse);
      expect(node.root, isNull);
      expect(node.fields, isEmpty);
      expect(node.typeParameters, isEmpty);
      expect(node.variantFactories, isEmpty);
      expect(node.userMembers, isEmpty);
      expect(node.variantsWithoutFromTrusted, isEmpty);
      expect(node.toString(), 'value:Node(kind=node)');
    });

    test('copyWith preserves untouched fields and list identities', () {
      final root = _node(
        cleanName: 'Root',
        principalKeyFields: const ['id'],
        replaySafe: true,
      );
      final node = ZorphyNodeIr(
        className: r'$Child',
        cleanName: 'Child',
        archetype: ArchetypeKind.entity,
        isSealedRoot: false,
        isAbstractIntermediate: true,
        isConcreteLeaf: false,
        superTypes: [root],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'type',
        discriminatorValue: 'child',
        qualifiedName: 'lib.dart#\$Child',
        principalKeyFields: const ['id'],
        replaySafe: true,
        isSyntheticLeaf: true,
        isUnion: true,
        root: root,
        fields: const [ZorphyFieldIr(name: 'id', type: 'String')],
        typeParameters: const ['T'],
        variantFactories: const [
          ZorphyVariantFactoryIr(name: 'child', variantClassName: r'$Child'),
        ],
        userMembers: const [
          ZorphyUserMemberIr(
            name: '',
            isFactory: true,
            returnType: null,
            typeParameters: [],
            parameters: [],
            bodySource: '',
            bodyIsLambda: false,
          ),
        ],
        variantsWithoutFromTrusted: const {'Child'},
      );

      final copy = node.copyWith();

      expect(copy.className, node.className);
      expect(copy.cleanName, node.cleanName);
      expect(copy.archetype, node.archetype);
      expect(copy.qualifiedName, node.qualifiedName);
      expect(copy.discriminatorValue, node.discriminatorValue);
      expect(copy.superTypes, same(node.superTypes));
      expect(copy.directSubTypes, same(node.directSubTypes));
      expect(copy.allConcreteLeaves, same(node.allConcreteLeaves));
      expect(copy.fields, same(node.fields));
      expect(copy.typeParameters, same(node.typeParameters));
      expect(copy.variantFactories, same(node.variantFactories));
      expect(copy.userMembers, same(node.userMembers));
      expect(
        copy.variantsWithoutFromTrusted,
        same(node.variantsWithoutFromTrusted),
      );
      expect(copy.root, same(node.root));
      expect(copy.principalKey, 'id');
      expect(copy.replaySafe, isTrue);
    });

    test('copyWith replaces every mutable field and boolean flag', () {
      final original = _node();
      final root = _node(cleanName: 'Root');
      final superTypes = [root];
      final directSubTypes = [_node(cleanName: 'Child')];
      final leaves = [_node(cleanName: 'Leaf')];
      final fields = [const ZorphyFieldIr(name: 'id', type: 'String')];
      final typeParameters = ['T'];
      final factories = [
        const ZorphyVariantFactoryIr(name: 'idle', variantClassName: r'$Idle'),
      ];
      final members = [
        const ZorphyUserMemberIr(
          name: 'make',
          isFactory: true,
          returnType: null,
          typeParameters: [],
          parameters: [],
          bodySource: 'idle()',
          bodyIsLambda: true,
        ),
      ];
      final variants = {'Idle'};

      final copy = original.copyWith(
        superTypes: superTypes,
        directSubTypes: directSubTypes,
        allConcreteLeaves: leaves,
        discriminatorKey: 'type',
        principalKeyFields: const ['uuid'],
        replaySafe: false,
        root: root,
        isSealedRoot: true,
        isAbstractIntermediate: true,
        isConcreteLeaf: false,
        isSyntheticLeaf: true,
        isUnion: true,
        fields: fields,
        typeParameters: typeParameters,
        variantFactories: factories,
        userMembers: members,
        variantsWithoutFromTrusted: variants,
      );

      expect(copy.superTypes, same(superTypes));
      expect(copy.directSubTypes, same(directSubTypes));
      expect(copy.allConcreteLeaves, same(leaves));
      expect(copy.discriminatorKey, 'type');
      expect(copy.principalKey, 'uuid');
      expect(copy.replaySafe, isFalse);
      expect(copy.root, same(root));
      expect(copy.isSealedRoot, isTrue);
      expect(copy.isAbstractIntermediate, isTrue);
      expect(copy.isConcreteLeaf, isFalse);
      expect(copy.isSyntheticLeaf, isTrue);
      expect(copy.isUnion, isTrue);
      expect(copy.fields, same(fields));
      expect(copy.typeParameters, same(typeParameters));
      expect(copy.variantFactories, same(factories));
      expect(copy.userMembers, same(members));
      expect(copy.variantsWithoutFromTrusted, same(variants));
    });

    test('copyWith can clear nullable inherited values', () {
      final node = _node(principalKeyFields: const ['id'], replaySafe: true);
      final copy = node.copyWith(
        principalKeyFields: const [],
        replaySafe: null,
      );

      expect(copy.principalKey, isNull);
      expect(copy.replaySafe, isNull);
    });

    test('copyWith preserves false boolean replacements', () {
      final node = ZorphyNodeIr(
        className: r'$Node',
        cleanName: 'Node',
        archetype: ArchetypeKind.value,
        isSealedRoot: true,
        isAbstractIntermediate: true,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: 'node',
        isSyntheticLeaf: true,
        isUnion: true,
      );

      final copy = node.copyWith(
        isSealedRoot: false,
        isAbstractIntermediate: false,
        isConcreteLeaf: false,
        isSyntheticLeaf: false,
        isUnion: false,
      );

      expect(copy.isSealedRoot, isFalse);
      expect(copy.isAbstractIntermediate, isFalse);
      expect(copy.isConcreteLeaf, isFalse);
      expect(copy.isSyntheticLeaf, isFalse);
      expect(copy.isUnion, isFalse);
    });
  });

  group('ZorphyNodeIr.isComputedMember', () {
    // A computed getter is not a payload field (issue #972): the emitters skip
    // a stored declaration of that name on the node and on every ancestor, so
    // the answer has to be "does this name appear", never "did I see a
    // different one". Each test below asks about a name the node does NOT
    // compute while the node computes something else — the shape a wrong
    // comparison answers true for.

    test('true for a name this node computes', () {
      final node = _node(computedGetters: [_computedGetter('documentId')]);
      expect(node.isComputedMember('documentId'), isTrue);
    });

    test('false for a name this node does not compute', () {
      final node = _node(
        computedGetters: [
          _computedGetter('documentId'),
          _computedGetter('label'),
        ],
      );
      expect(node.isComputedMember('documentId'), isTrue);
      expect(
        node.isComputedMember('subtitle'),
        isFalse,
        reason: 'the node computes documentId and label, not subtitle',
      );
      expect(node.isComputedMember('lab'), isFalse, reason: 'no prefix match');
    });

    test('false on a node that computes nothing', () {
      expect(_node().isComputedMember('documentId'), isFalse);
    });

    test('true for a name an ancestor computes', () {
      final ancestor = _node(
        className: r'$Base',
        cleanName: 'Base',
        computedGetters: [_computedGetter('documentId')],
      );
      final leaf = _node(
        className: r'$Leaf',
        cleanName: 'Leaf',
        superTypes: [ancestor],
      );
      expect(leaf.isComputedMember('documentId'), isTrue);
    });

    test('false for a name only an ancestor does not compute either', () {
      final grandparent = _node(
        className: r'$Root',
        cleanName: 'Root',
        computedGetters: [_computedGetter('documentId')],
      );
      final ancestor = _node(
        className: r'$Base',
        cleanName: 'Base',
        superTypes: [grandparent],
        computedGetters: [_computedGetter('label')],
      );
      final leaf = _node(
        className: r'$Leaf',
        cleanName: 'Leaf',
        superTypes: [ancestor, grandparent],
      );

      expect(leaf.isComputedMember('documentId'), isTrue);
      expect(leaf.isComputedMember('label'), isTrue);
      expect(
        leaf.isComputedMember('subtitle'),
        isFalse,
        reason:
            'neither the leaf nor either ancestor computes subtitle, so the '
            'emitters must keep a stored field of that name',
      );
    });

    test('a node computes its own name independently of its ancestors', () {
      final ancestor = _node(
        className: r'$Base',
        cleanName: 'Base',
        computedGetters: [_computedGetter('label')],
      );
      final leaf = _node(
        className: r'$Leaf',
        cleanName: 'Leaf',
        superTypes: [ancestor],
        computedGetters: [_computedGetter('documentId')],
      );

      expect(leaf.isComputedMember('documentId'), isTrue);
      expect(leaf.isComputedMember('label'), isTrue);
      expect(leaf.isComputedMember('unrelated'), isFalse);
    });
  });

  group('PolymorphicIr', () {
    test('empty graph has no nodes roots diagnostics or errors', () {
      expect(PolymorphicIr.empty.nodes, isEmpty);
      expect(PolymorphicIr.empty.roots, isEmpty);
      expect(PolymorphicIr.empty.diagnostics, isEmpty);
      expect(PolymorphicIr.empty.hasErrors, isFalse);
      expect(PolymorphicIr.empty.rootFor('Node'), isNull);
      expect(PolymorphicIr.empty.nodeFor(r'$Node'), isNull);
    });

    test('hasErrors reflects every blocking diagnostic', () {
      final ir = PolymorphicIr(
        nodes: const {},
        roots: const [],
        diagnostics: const [
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
            nodeName: r'$Node',
            message: 'missing key',
          ),
        ],
      );

      expect(ir.hasErrors, isTrue);
    });

    test('rootFor returns the matching root or null', () {
      final first = _node(cleanName: 'First');
      final second = _node(
        className: r'$Second',
        cleanName: 'Second',
        archetype: ArchetypeKind.state,
      );
      final ir = PolymorphicIr(
        nodes: const {},
        roots: [first, second],
        diagnostics: const [],
      );

      expect(ir.rootFor('First'), same(first));
      expect(ir.rootFor('Second'), same(second));
      expect(ir.rootFor('Missing'), isNull);
    });

    test('nodeFor checks direct keys then scans declared class names', () {
      final direct = _node(className: 'direct-key');
      final qualified = _node(className: r'$Qualified');
      final ir = PolymorphicIr(
        nodes: {'direct-key': direct, 'lib.dart#\$Qualified': qualified},
        roots: const [],
        diagnostics: const [],
      );

      expect(ir.nodeFor('direct-key'), same(direct));
      expect(ir.nodeFor(r'$Qualified'), same(qualified));
      expect(ir.nodeFor('missing'), isNull);
    });
  });

  group('ZorphyNodeIr.isComputedMember', () {
    const label = ZorphyUserMemberIr(
      name: 'label',
      isFactory: false,
      returnType: 'String',
      typeParameters: [],
      parameters: [],
      bodySource: "'label'",
      bodyIsLambda: true,
    );

    test('finds a computed getter on the node itself', () {
      final node = _node().copyWith(computedGetters: const [label]);
      expect(node.isComputedMember('label'), isTrue);
      expect(node.isComputedMember('other'), isFalse);
    });

    test('finds a computed getter inherited from an ancestor', () {
      final root = _node(cleanName: 'Root')
          .copyWith(computedGetters: const [label]);
      final node = _node(cleanName: 'Child').copyWith(superTypes: [root]);
      expect(node.isComputedMember('label'), isTrue);
      expect(node.isComputedMember('other'), isFalse);
    });
  });
}
