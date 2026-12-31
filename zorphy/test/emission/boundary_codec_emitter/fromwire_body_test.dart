// Paired test for lib/src/emission/boundary_codec_emitter/fromwire_body.dart:
// the fromWire dispatch bodies emitted for a polymorphic root — the
// discriminator switch that routes each wire tag to its leaf decoder. Exercises
// the private part through the public ArchetypeComposer facade.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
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
  final root = Directory('test/.pairing_fromwire_tmp').absolute;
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

void main() {
  test(
    'a union root emits a fromWire dispatch over the discriminator tags',
    () async {
      final out = await _compose(_unionSource);
      // _dispatchFromWireBody emits `fromWire` with a switch over the leaf
      // discriminator values, falling back to a BoundaryErr for an unknown tag.
      expect(out, contains('fromWire'));
      expect(out, contains('switch'));
    },
  );

  test('two leaves sharing a className decode their own qualified fields and '
      'pointer constants (#1447)', () {
    ZorphyNodeIr leaf(String qualifiedName) => ZorphyNodeIr(
      className: r'$Leaf',
      qualifiedName: qualifiedName,
      cleanName: 'Leaf',
      archetype: ArchetypeKind.value,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: 'leaf',
      fields: const [],
    );
    final alpha = leaf('alpha.dart#\$Leaf');
    final beta = leaf('beta.dart#\$Leaf');
    final fields = {
      nodeMapKey(alpha): const [BoundaryField(name: 'local', type: 'String')],
      nodeMapKey(beta): const [BoundaryField(name: 'other', type: 'String')],
    };
    const pointerConstNames = {
      'alpha.dart#\$Leaf': {'local': 'localPointer'},
      'beta.dart#\$Leaf': {'other': 'otherPointer'},
    };
    const emitter = BoundaryCodecEmitter(pointerConstNames: pointerConstNames);
    String render(ZorphyNodeIr node) => ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = 'Probe';
        c.methods.add(emitter.fromWire(node, fields));
      }),
    ]);

    final alphaCode = render(alpha);
    expect(alphaCode, contains('raw_local'));
    expect(alphaCode, contains('localPointer'));
    expect(alphaCode, isNot(contains('raw_other')));
    expect(alphaCode, isNot(contains('otherPointer')));

    final betaCode = render(beta);
    expect(betaCode, contains('raw_other'));
    expect(betaCode, contains('otherPointer'));
    expect(betaCode, isNot(contains('raw_local')));
    expect(betaCode, isNot(contains('localPointer')));
  });
  test('the declared-schemaVersion arm and the typed ignored-field violation '
      '(#1692 conversion)', () {
    // A node that DECLARES a schemaVersion field owns the reserved wire key:
    // the fromWire body keeps the plain `var rawMap = raw;` alias instead of
    // the envelope prologue, and an ignored field without a default or
    // nullability records the typed `ignored_field` FieldViolation.
    final node = ZorphyNodeIr(
      className: r'$Cfg',
      qualifiedName: 'cfg.dart#\$Cfg',
      cleanName: 'Cfg',
      archetype: ArchetypeKind.value,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: 'cfg',
      fields: const [],
    );
    final fields = {
      nodeMapKey(node): const [
        BoundaryField(name: 'schemaVersion', type: 'int'),
        BoundaryField(name: 'note', type: 'String', ignore: true),
      ],
    };
    const emitter = BoundaryCodecEmitter();
    final code = ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = 'Probe';
        c.methods.add(emitter.fromWire(node, fields));
      }),
    ]);
    final flat = code.replaceAll(RegExp(r'\s+'), ' ');

    expect(code, contains('var rawMap = raw;'));
    expect(code, isNot(contains('persistedVersion')));
    expect(
      flat,
      contains(
        "violations.add( FieldViolation( path: '/note', expected: 'an "
        "ignored field needs a constructor default or a nullable type', "
        "actual: 'none', code: 'ignored_field', ), );",
      ),
    );
  });

  test(
    'a \$-bearing field key is escaped in the fromWire body (#534)',
    () async {
      const source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity()
class $Item {
  final String $price;
  const $Item(this.$price);
}
''';
      final out = await _compose(source);
      expect(out, contains(r'\$price'));
      expect(out, isNot(contains(r"map['$price']")));
    },
  );
}
