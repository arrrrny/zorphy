// Tests for ISSUE-002 (arrrrny/zorphy#177): the unified `PolymorphicIr`.
//
// The IR is built from resolved analyzer elements (the same view the
// generator sees), so every fixture here is real Dart source written to a
// temp directory and resolved through `AnalysisContextCollection` — the
// pattern `test/generation/issue_142_cross_library_sealed_test.dart` already
// uses for element-level work.
//
// Coverage:
//   - 1-level, 2-level and 3-level `implements $Parent` trees;
//   - `@ZorphyUnion` lowering into the same synthetic-leaf shape;
//   - inherited `principalKey` and per-leaf `replaySafe` resolution;
//   - the compile-time diagnostics ZORPHY_E001..ZORPHY_E003.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Writes [sources] (file name -> contents) into a fresh temp directory,
/// resolves the library at [libraryName] and hands its classes to
/// [HierarchyResolver.resolveLibrary].
Future<PolymorphicIr> _resolve(
  Map<String, String> sources, {
  String libraryName = 'nodes.dart',
}) async {
  final root = Directory('test/.polymorphic_ir_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/$libraryName';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// Single-library fixture with a three-level `implements $Parent` tree:
/// `$UiNode` -> `$InteractiveUiNode` -> `$ZfaButtonNode`.
const _threeLevel =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

@ZorphyState()
abstract class \$UiNode {
  String get id;
}

@ZorphyState()
abstract class \$InteractiveUiNode implements \$UiNode {
  bool get enabled;
}

@ZorphyState()
class \$ZfaButtonNode implements \$InteractiveUiNode {
  String get label;
}
''';

void main() {
  group('PolymorphicIr — multi-level implements \$Parent', () {
    test(
      'a 3-level tree produces one sealed root and one concrete leaf',
      () async {
        final ir = await _resolve({'nodes.dart': _threeLevel});

        expect(ir.roots, hasLength(1));
        final root = ir.rootFor('UiNode');
        expect(root, isNotNull);
        expect(root!.archetype, ArchetypeKind.state);
        expect(root.isSealedRoot, isTrue);
        expect(root.isAbstractIntermediate, isFalse);
        expect(root.isConcreteLeaf, isFalse);
        expect(root.discriminatorKey, 'kind');
        expect(root.discriminatorValue, 'ui_node');

        // `$InteractiveUiNode` is the middle node: neither root nor leaf.
        final middle = root.directSubTypes.single;
        expect(middle.className, r'$InteractiveUiNode');
        expect(middle.cleanName, 'InteractiveUiNode');
        expect(middle.isAbstractIntermediate, isTrue);
        expect(middle.isSealedRoot, isFalse);
        expect(middle.isConcreteLeaf, isFalse);
        expect(middle.discriminatorValue, 'interactive_ui_node');

        // `$ZfaButtonNode` closes the hierarchy.
        final leaf = middle.directSubTypes.single;
        expect(leaf.className, r'$ZfaButtonNode');
        expect(leaf.cleanName, 'ZfaButtonNode');
        expect(leaf.isConcreteLeaf, isTrue);
        expect(leaf.discriminatorValue, 'zfa_button_node');
        expect(leaf.directSubTypes, isEmpty);

        // Both the middle node and the leaf are reachable from the root,
        // transitively, through the same single graph.
        expect(root.superTypes, isEmpty);
        expect(middle.superTypes.map((n) => n.cleanName), ['UiNode']);
        expect(leaf.superTypes.map((n) => n.cleanName), [
          'InteractiveUiNode',
          'UiNode',
        ]);
        expect(root.allConcreteLeaves.map((n) => n.cleanName), [
          'ZfaButtonNode',
        ]);
      },
    );

    test('a 1-level hierarchy is a root with one direct leaf', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Money {
  int get cents;
}

@ZorphyValue()
class \$Usd implements \$Money {
  int get cents;
}
''',
      });

      final root = ir.rootFor('Money')!;
      expect(root.isSealedRoot, isTrue);
      expect(root.directSubTypes.map((n) => n.cleanName), ['Usd']);
      expect(root.allConcreteLeaves.map((n) => n.cleanName), ['Usd']);
      expect(root.directSubTypes.single.superTypes.map((n) => n.cleanName), [
        'Money',
      ]);
    });

    test('two sibling leaves share one root', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  double get area;
}

@ZorphyValue()
class \$Circle implements \$Shape {
  double get area;
}

@ZorphyValue()
class \$Square implements \$Shape {
  double get area;
}
''',
      });

      final root = ir.rootFor('Shape')!;
      expect(root.directSubTypes.map((n) => n.cleanName).toSet(), {
        'Circle',
        'Square',
      });
      expect(root.allConcreteLeaves.map((n) => n.cleanName).toSet(), {
        'Circle',
        'Square',
      });
      expect(ir.roots, hasLength(1));
    });
  });

  group('multi-file hierarchies', () {
    test('a subtype in another library joins the same hierarchy', () async {
      final root = Directory('test/.polymorphic_ir_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('multifile_');
      addTearDown(() {
        final rootDir = Directory(root);
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      File('${fixture.path}/base_node.dart').writeAsStringSync(
        '$_annotationImport'
        '''
part 'base_node.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$UiNode {
  String get id;
}
''',
      );
      File('${fixture.path}/button_node.dart').writeAsStringSync(
        '$_annotationImport'
        '''
import 'base_node.dart';

part 'button_node.zorphy.dart';

@ZorphyEntity()
class \$ZfaButtonNode implements \$UiNode {
  String get label;
}
''',
      );
      final basePath = '${fixture.path}/base_node.dart';
      final buttonPath = '${fixture.path}/button_node.dart';
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final base =
          await collection
                  .contextFor(basePath)
                  .currentSession
                  .getResolvedLibrary(basePath)
              as ResolvedLibraryResult;
      final button =
          await collection
                  .contextFor(buttonPath)
                  .currentSession
                  .getResolvedLibrary(buttonPath)
              as ResolvedLibraryResult;

      final ir = HierarchyResolver.resolveLibraries([
        base.element,
        button.element,
      ]);
      await collection.dispose();

      final rootNode = ir.rootFor('UiNode')!;
      expect(rootNode.allConcreteLeaves.map((n) => n.cleanName), [
        'ZfaButtonNode',
      ]);
      expect(rootNode.directSubTypes.single.cleanName, 'ZfaButtonNode');

      // The cross-library child must carry the root's inherited values, not
      // just its name — the shape the name-only assertions used to let pass
      // (finding: cross-library children never received inherited values).
      final leaf = rootNode.allConcreteLeaves.single;
      expect(leaf.principalKey, 'id');
      expect(leaf.discriminatorKey, 'kind');
      expect(ir.nodeFor(r'$ZfaButtonNode'), isNotNull);

      // `superTypes` must reference the resolved root node, not a stub —
      // checking the clean name proves it resolved to the real ancestor.
      expect(leaf.superTypes.map((n) => n.cleanName), ['UiNode']);
      expect(leaf.superTypes.single.principalKey, 'id');
    });
  });

  group('@ZorphyUnion lowering', () {
    test('union variants lower to synthetic concrete leaves', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$AsyncStatus {
  factory \$AsyncStatus.loading() = \$Loading;
  factory \$AsyncStatus.ready(String value) = \$Ready;
}

@ZorphyValue()
class \$Loading {
  String get kind;
}

@ZorphyValue()
class \$Ready {
  String get kind;
  String get value;
}
''',
      });

      final union = ir.rootFor('AsyncStatus');
      expect(union, isNotNull);
      expect(union!.isSealedRoot, isTrue);
      expect(union.archetype, ArchetypeKind.value);
      expect(union.directSubTypes.map((n) => n.cleanName).toSet(), {
        'Loading',
        'Ready',
      });
      expect(union.allConcreteLeaves, hasLength(2));
    });

    test('union and implements forms produce the same structure', () async {
      final viaImplements = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Status {
  String get kind;
}

@ZorphyValue()
class \$Loading implements \$Status {
  String get kind;
}
''',
      });
      final viaUnion = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$Status {
  factory \$Status.loading() = \$Loading;
}

@ZorphyValue()
class \$Loading {
  String get kind;
}
''',
      }, libraryName: 'nodes.dart');

      String shape(PolymorphicIr ir) => ir.roots
          .map(
            (root) =>
                '${root.cleanName}(${root.archetype.name}){'
                'sealed=${root.isSealedRoot},'
                'leaves=${root.allConcreteLeaves.map((n) => n.cleanName).toList()}'
                '}',
          )
          .join(',');

      expect(shape(viaUnion), shape(viaImplements));
    });
  });

  group('inherited principalKey', () {
    test('a subtype inherits the root principalKey', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String get id;
  String get name;
}

@ZorphyEntity()
class \$Book implements \$Product {
  String get title;
}
''',
      });

      final root = ir.rootFor('Product')!;
      expect(root.principalKey, 'id');
      final leaf = root.allConcreteLeaves.single;
      expect(leaf.principalKey, 'id');
      expect(ir.diagnostics.where((d) => d.isError), isEmpty);
    });

    test(
      'ZORPHY_E001: an entity root without principalKey is an error',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              '''
part 'nodes.zorphy.dart';

@ZorphyEntity()
abstract class \$Product {
  String get id;
}
''',
        });

        expect(
          ir.diagnostics.map((d) => d.code),
          contains(ZorphyDiagnosticCode.e001MissingPrincipalKey),
        );
      },
    );

    test('ZORPHY_E001: a nullable principalKey field is an error', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String? get id;
}
''',
      });

      expect(
        ir.diagnostics.map((d) => d.code),
        contains(ZorphyDiagnosticCode.e001MissingPrincipalKey),
      );
    });

    test(
      'ZORPHY_E001: a non-String/int principalKey field is an error',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  double get id;
}
''',
        });

        expect(
          ir.diagnostics.map((d) => d.code),
          contains(ZorphyDiagnosticCode.e001MissingPrincipalKey),
        );
      },
    );

    test(
      'ZORPHY_E001: an archetype declared without the \$ prefix names \$Name',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class Product {
  String get id;
}
''',
        });

        final diagnostic = ir.diagnostics.singleWhere(
          (d) =>
              d.code == ZorphyDiagnosticCode.e001MissingPrincipalKey &&
              d.nodeName == 'Product',
        );
        final diag = diagnostic.render();
        expect(diag, contains('ZORPHY_E001'));
        expect(diag, contains('Product'));
        expect(diagnostic.message, isNot(matches(RegExp(r':\d+:\d+'))));
        expect(diag, contains(' (${diagnostic.line}:${diagnostic.column})'));
        expect(
          diag,
          contains(
            '--> fix: declare the archetype as `abstract class '
            '\$Product`',
          ),
        );
      },
    );

    test('ZORPHY_E001: every archetype decorator without the \$ prefix is '
        'reported', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class PlainValue {}

@ZorphyState()
abstract class PlainState {}

@ZorphyIntent()
abstract class PlainIntent {}
''',
      });

      final reported = ir.diagnostics
          .where(
            (d) =>
                d.code == ZorphyDiagnosticCode.e001MissingPrincipalKey &&
                d.message.contains('Invalid archetype declaration'),
          )
          .map((d) => d.nodeName)
          .toSet();
      expect(reported, {'PlainValue', 'PlainState', 'PlainIntent'});
    });
  });

  group('replaySafe resolution', () {
    test('a sealed intent root baseline is overridden by a leaf', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$Command {
  String get id;
}

@ZorphyIntent(replaySafe: true)
class \$Undo implements \$Command {
  String get target;
}
''',
      });

      final root = ir.rootFor('Command')!;
      expect(root.replaySafe, isFalse);
      expect(root.allConcreteLeaves.single.replaySafe, isTrue);
    });
  });

  group('compile-time diagnostics', () {
    test(
      'ZORPHY_E002: mixing archetypes in one hierarchy is an error',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Money {
  int get cents;
}

@ZorphyEntity(principalKey: #id)
class \$Price implements \$Money {
  String get id;
}
''',
        });

        expect(
          ir.diagnostics.map((d) => d.code),
          contains(ZorphyDiagnosticCode.e002MixedArchetypes),
        );
      },
    );

    test(
      'ZORPHY_E003: duplicate discriminatorValue in a hierarchy is an error',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              '''
part 'nodes.zorphy.dart';

// `AB` and `aB` both snake_case to `a_b`, so the two leaves collide.
@ZorphyValue()
abstract class \$Root {
  String get kind;
}

@ZorphyValue()
class \$AB implements \$Root {
  String get kind;
}

@ZorphyValue()
class \$aB implements \$Root {
  String get kind;
}
''',
        });

        expect(
          ir.diagnostics.map((d) => d.code),
          contains(ZorphyDiagnosticCode.e003DuplicateDiscriminator),
        );
      },
    );

    test('ZORPHY_E006: duplicate intent names render as ZORPHY_E006', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true, name: 'shared')
abstract class \$SharedRootIntent {}

@ZorphyIntent(replaySafe: true, name: 'shared')
abstract class \$SharedLeafIntent implements \$SharedRootIntent {}
''',
      });

      final diagnostic = ir.diagnostics.singleWhere(
        (d) => d.code == ZorphyDiagnosticCode.e006DuplicateIntentName,
      );
      expect(diagnostic.codeName, 'ZORPHY_E006');
      expect(diagnostic.render(), startsWith('ZORPHY_E006: '));
    });
  });

  group('discriminator', () {
    test('the root discriminator key is inherited by every node', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyState(discriminator: 'variant')
abstract class \$Node {
  String get id;
}

@ZorphyState()
class \$Leaf implements \$Node {
  String get label;
}
''',
      });

      final root = ir.rootFor('Node')!;
      expect(root.discriminatorKey, 'variant');
      expect(root.allConcreteLeaves.single.discriminatorKey, 'variant');
    });
  });

  // Issue #823: the spec's `const` unnamed constructor is carried on the node
  // so the emitter can mirror it onto the concrete class. `null` is the
  // "declared none" state every spec before #823 is in, and the field has to
  // survive `copyWith` — the resolver re-wires nodes through it, and a flag
  // dropped there would silently disable the mirroring for any tree that gets
  // copied.
  group('constConstructorParams (issue #823)', () {
    test('the spec\'s const unnamed constructor is carried with its '
        'requiredness and default', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$ZfaRoute {
  final String path;
  final String? name;
  final List<Type> middleware;

  const \$ZfaRoute({
    required this.path,
    this.name,
    this.middleware = const <Type>[],
  });
}
''',
      });

      final node = ir.nodeFor('\$ZfaRoute')!;
      final params = node.constConstructorParams!;
      expect(params.map((p) => p.name), ['path', 'name', 'middleware']);
      expect(params.map((p) => p.isNamed), everyElement(isTrue));
      expect(params.map((p) => p.isRequired), [
        true,
        false,
        false,
      ], reason: '`required this.path` is the only required parameter');
      expect(params.map((p) => p.defaultValue), [
        null,
        null,
        'const <Type>[]',
      ], reason: 'the field-formal default travels with the parameter');
    });

    test('a spec with no const unnamed constructor carries null', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Ticket {
  String get id;
  int get seats;
}
''',
      });

      expect(ir.nodeFor('\$Ticket')!.constConstructorParams, isNull);
    });

    test('a const NAMED constructor is not the unnamed one', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Named {
  final String id;

  const \$Named.fromSpec({required this.id});
}
''',
      });

      expect(ir.nodeFor('\$Named')!.constConstructorParams, isNull);
    });

    test('copyWith preserves the parameter list', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Kept {
  final String id;

  const \$Kept({required this.id});
}
''',
      });

      final node = ir.nodeFor('\$Kept')!;
      final copied = node.copyWith(isUnion: true);
      expect(
        copied.constConstructorParams,
        same(node.constConstructorParams),
        reason: 'a resolver re-wiring pass must not drop the flag',
      );
    });

    // The carry is SIGNATURE ONLY: a declaration that also states an
    // invariant or a transform states something a mirrored field formal
    // cannot reproduce, so nothing is carried and the concrete class keeps
    // today's `fromTrusted`-only surface (issue #823 review).
    test('an assert on the declaration is not carried', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Money {
  final int cents;

  const \$Money(this.cents) : assert(cents >= 0);
}
''',
      });

      expect(ir.nodeFor('\$Money')!.constConstructorParams, isNull);
    });

    test('an initializer-list transform is not carried', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Clamped {
  final String id;
  final int seats;

  const \$Clamped({required this.id, required int seats})
      : seats = seats < 0 ? 0 : seats;
}
''',
      });

      expect(ir.nodeFor('\$Clamped')!.constConstructorParams, isNull);
    });

    test('a default naming an own static member is not carried', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Example {
  static const fallback = 'x';

  final String id;
  final String label;

  const \$Example({required this.id, this.label = fallback});
}
''',
      });

      expect(ir.nodeFor('\$Example')!.constConstructorParams, isNull);
    });

    test('a default naming another type\'s static is carried', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

class Tier {
  static const pro = 'pro';
}

@ZorphyValue()
final class \$Plan {
  final String id;
  final String tier;

  const \$Plan({required this.id, this.tier = Tier.pro});
}
''',
      });

      final params = ir.nodeFor('\$Plan')!.constConstructorParams!;
      expect(params.map((p) => p.defaultValue), [null, 'Tier.pro']);
    });
  });

  group('@ZorphyRedacted (zorphy#969)', () {
    test('the flag is read from a getter and from a real field, off by '
        'default', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$CookieRecord {
  String get name;

  @ZorphyRedacted()
  String get value;
}

@ZorphyValue()
class \$Credential {
  final String user;

  @ZorphyRedacted()
  final String password;

  const \$Credential({required this.user, required this.password});
}
''',
      });

      // The abstract getter carries the annotation itself; its declaring-field
      // lookup is null, so this pins the getter arm.
      expect(
        {
          for (final field in ir.nodeFor(r'$CookieRecord')!.fields)
            field.name: field.isRedacted,
        },
        {'name': false, 'value': true},
      );

      // The real field carries it; its implicit getter does not, so this pins
      // the declaring-field arm.
      expect(
        {
          for (final field in ir.nodeFor(r'$Credential')!.fields)
            field.name: field.isRedacted,
        },
        {'user': false, 'password': true},
      );
    });
  });

  group('ZorphyFieldIr.mockHint (zorphy#1073/#1076)', () {
    test('defaults to null and carries the lowered hint', () async {
      expect(const ZorphyFieldIr(name: 'x', type: 'String').mockHint, isNull);

      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Probe {
  @ZorphyMock(preset: 'email')
  String get email;

  @ZorphyMock(example: [7, 8])
  List<int> get numbers;
}
''',
      });

      final fields = {
        for (final field in ir.nodeFor(r'$Probe')!.fields) field.name: field,
      };
      expect(fields['email']!.mockHint?.preset, 'email');
      expect(fields['email']!.mockHint?.example, isNull);
      expect(fields['numbers']!.mockHint?.example, [7, 8]);
    });
  });

  group('@ZorphyMock hint on the field IR (zorphy#1073)', () {
    test('is carried from the source and absent by default', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Hinted {
  @ZorphyMock(preset: 'email', example: 'a@b.c')
  String get email;

  String get plain;
}
''',
      });

      final fields = ir.nodeFor(r'$Hinted')!.fields;
      final email = fields.singleWhere((field) => field.name == 'email');
      expect(email.mockHint!.preset, 'email');
      expect(email.mockHint!.example, 'a@b.c');
      expect(
        fields.singleWhere((field) => field.name == 'plain').mockHint,
        isNull,
      );
    });
  });
}
