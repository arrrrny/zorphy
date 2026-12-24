// Paired test for lib/src/emission/mock_fixture_emitter.dart: the collection
// seed branches must forward the depth expression the caller supplied, and a
// `@ZorphyMock(example: …)` must seed its field.
//
// A `samplePatch()` has no `depth` parameter of its own (the emitter passes
// the literal `1`), so any branch that drops the expression emits
// `depth + 1` into a method where `depth` is unbound and the generated
// library stops compiling. The Set fallback was the one branch that dropped
// it (arrrrny/zorphy#1076).

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

ZorphyNodeIr _node({
  required String className,
  bool isSealedRoot = false,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  String? principalKey,
  String discriminatorValue = '',
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.entity,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: superTypes.isNotEmpty && children.isNotEmpty,
  isConcreteLeaf: children.isEmpty,
  superTypes: superTypes,
  directSubTypes: children,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: discriminatorValue,
  principalKeyFields: principalKey == null
      ? const []
      : List<String>.unmodifiable([principalKey]),
  replaySafe: null,
  isSyntheticLeaf: false,
  fields: fields,
);

/// The substring of [out] between [from] and the first [to] after it.
String _slice(String out, String from, String to) {
  final start = out.indexOf(from);
  expect(start, isNot(-1), reason: 'missing "$from" in:\n$out');
  final end = out.indexOf(to, start + from.length);
  expect(end, isNot(-1), reason: 'missing "$to" after "$from" in:\n$out');
  return out.substring(start, end);
}

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<String> _compose(String source) async {
  final root = Directory('test/.mock_fixture_emitter_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/probe.dart';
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

/// The body of the declaration starting at [signature], up to its closing
/// brace at method indentation.
String _bodyOf(String source, String signature) {
  final start = source.indexOf(signature);
  expect(
    start,
    isNonNegative,
    reason: 'no `$signature` in the composed source',
  );
  final end = source.indexOf('\n  }', start);
  expect(end, isNonNegative, reason: 'unterminated `$signature`');
  return source.substring(start, end);
}

/// Runs [composed] with [body] as `main` inside `example/` and returns its
/// combined stdout+stderr.
String _run(String composed, String body) {
  final directory = Directory('example/.dart_tool')
      .createTempSync('mock_fixture_emitter_program_')
      .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

void main() {
$body
}
''');
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    file.path,
  ], workingDirectory: 'example');
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  return output;
}

const _setSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class $LocalValue {
  factory $LocalValue.text(String name) = $LocalValueText;
}

class $LocalValueText implements $LocalValue {
  final String name;
  const $LocalValueText(this.name);
}

@ZorphyEntity(principalKey: #id)
abstract class $ProbeDoc {
  String get id;

  // The CONCRETE union root, not the `$` contract: the field names a class
  // this run emits, so the Set fallback is the only place its depth is decided.
  Set<List<LocalValue>> get values;
}
''';

const _hintSource = r'''
@ZorphyValue()
abstract class $HintDoc {
  @ZorphyMock(example: [7, 8])
  List<int> get numbers;

  @ZorphyMock(example: {7, 8})
  Set<int> get tags;

  @ZorphyMock(example: {'a': 10})
  Map<String, int> get prices;

  @ZorphyMock(example: 'plain')
  String get label;
}
''';

/// Two union members implement the SAME wire interface, which a field of the
/// union root delegates to: the composer must drop the ambiguous contract
/// instead of seeding either member.
const _ambiguousInterfaceSource = r'''
abstract interface class Shared {
  static ZorphyBoundaryResult<Shared> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});
}

@ZorphyUnion()
abstract class $Choice {
  factory $Choice.a() = $ChoiceA;
  factory $Choice.b() = $ChoiceB;
}

class $ChoiceA implements $Choice, Shared {
  static ZorphyBoundaryResult<ChoiceA> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => const {};
}

class $ChoiceB implements $Choice, Shared {
  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => const {};
}

@ZorphyEntity(principalKey: #id)
abstract class $Holder {
  String get id;
  $ChoiceA get choice;
  Shared? get shared;
}
''';

void main() {
  group('collection seeds forward the depth expression', () {
    /// A single leaf entity with one field per collection shape that recurses
    /// into a known contract's `MockData`.
    ZorphyNodeIr parent() => _node(
      className: r'$Parent',
      isSealedRoot: true,
      principalKey: 'id',
      fields: const [
        ZorphyFieldIr(name: 'id', type: 'String'),
        ZorphyFieldIr(name: 'fromList', type: r'List<List<Child>>'),
        ZorphyFieldIr(name: 'fromSet', type: r'Set<List<Child>>'),
        ZorphyFieldIr(name: 'fromMap', type: r'Map<String, List<Child>>'),
      ],
    );

    late String out;

    setUpAll(() {
      // `$Child` is a sibling root's node in a real composition; naming it as
      // a known contract is what makes the nested seed resolvable here.
      out = MockFixtureEmitter().emit(parent(), knownContracts: {'Child'});
    });

    test('samplePatch has no depth parameter, so no branch names depth + 1', () {
      final patch = _slice(out, 'samplePatch()', 'return patch;');
      expect(
        patch,
        isNot(contains('depth + 1')),
        reason:
            'samplePatch() is emitted with the literal depth 1; a branch that '
            'drops the expression emits an unbound `depth`:\n$patch',
      );
      expect(patch, contains('depth: 1'));
    });

    /// The emitted `patch = patch.with<Name>(…);` statement, whitespace
    /// collapsed so a multi-line literal matches a one-line pattern.
    String statement(String name) {
      final flat = _slice(
        out,
        'samplePatch()',
        'return patch;',
      ).replaceAll(RegExp(r'\s+'), ' ');
      final start = flat.indexOf('with$name(');
      expect(start, isNot(-1), reason: 'no with$name in:\n$flat');
      final end = flat.indexOf(');', start);
      return flat.substring(start, end);
    }

    test('the List branch keeps the literal depth', () {
      final stmt = statement('FromList');
      expect(stmt, contains('depth: 1'));
      expect(stmt, isNot(contains('depth + 1')));
    });

    test('the Set branch keeps the literal depth', () {
      final stmt = statement('FromSet');
      expect(stmt, contains('depth: 1'));
      expect(stmt, isNot(contains('depth + 1')));
    });

    test('the Map branch keeps the literal depth', () {
      final stmt = statement('FromMap');
      expect(stmt, contains('depth: 1'));
      expect(stmt, isNot(contains('depth + 1')));
    });
  });

  group('a string example keeps its exact value', () {
    String emitted(Object? example) => MockFixtureEmitter().emit(
      _node(
        className: r'$Parent',
        fields: [
          ZorphyFieldIr(
            name: 'label',
            type: 'String',
            mockHint: ZorphyMock(example: example),
          ),
        ],
      ),
    );

    // `literalString` escapes quotes and newlines only: an unescaped `$` is
    // read back as an interpolation and a `\` escapes its neighbour, so the
    // generated library either does not compile or seeds a different value
    // (arrrrny/zorphy#1077 review).
    test('a dollar sign is emitted as text, not an interpolation', () {
      expect(emitted(r'$missing'), contains(r"r'$missing'"));
    });

    test('a backslash is preserved', () {
      expect(emitted(r'a\nb'), contains(r"r'a\nb'"));
    });

    test('an ordinary string stays a plain literal', () {
      expect(emitted('hello'), contains("'hello'"));
    });

    test('a non-fitting example does not seed the field (#1303)', () {
      // The int example does not fit the String field: the hint is unusable
      // and the type-derived default must be used instead. The `&&` -> `||`
      // mutation of the fit check would splice the non-fitting example in.
      expect(emitted(999), isNot(contains('999')));
    });
  });

  group('Set fallback forwards depthExpression (zorphy#1076)', () {
    late String out;

    setUpAll(() async {
      out = await _compose('$_annotationImport$_setSource');
    });

    test('samplePatch uses the literal depth for a nested Set element', () {
      final samplePatch = _bodyOf(out, 'ProbeDocPatch samplePatch() {');
      expect(samplePatch, contains('depth: 1'));
      expect(
        samplePatch,
        isNot(contains('depth + 1')),
        reason: 'samplePatch declares no `depth` parameter',
      );
    });

    test('single() keeps the incremented depth', () {
      final single = _bodyOf(out, 'ProbeDoc single({');
      expect(single, contains('depth: depth + 1'));
    });

    test('the composed library compiles and runs', () {
      final output = _run(out, """
  final doc = ProbeDocMockData.single(seed: 1);
  print('values=\${doc.values}');
  print('patch=\${ProbeDocMockData.samplePatch()}');
""");
      expect(output, contains('patch='));
    });
  });

  group('collection examples seed their field (zorphy#1076)', () {
    test('the composed program prints every example', () async {
      final out = await _compose('$_annotationImport$_hintSource');
      final output = _run(out, """
  final hints = HintDocMockData.single(seed: 1);
  print('numbers=\${hints.numbers}');
  print('tags=\${hints.tags}');
  print('prices=\${hints.prices}');
  print('label=\${hints.label}');
""");
      expect(output, contains('numbers=[7, 8]'));
      expect(output, contains('tags={7, 8}'));
      expect(output, contains('prices={a: 10}'));
      expect(output, contains('label=plain'));
    });
  });

  group(
    'interface-typed fields seed the implementing contract (zorphy#1238)',
    () {
      test(
        'the interface resolves to the contract whose MockData seeds it',
        () {
          final out = MockFixtureEmitter().emit(
            _node(
              className: r'$Parent',
              isSealedRoot: true,
              principalKey: 'id',
              fields: const [
                ZorphyFieldIr(name: 'id', type: 'String'),
                ZorphyFieldIr(name: 'adapter', type: 'Adapter'),
              ],
            ),
            knownContracts: {'Child'},
            interfaceContracts: {'Adapter': 'Child'},
          );
          final single = _bodyOf(out, 'Parent single({');
          expect(
            single,
            contains('ChildMockData.single'),
            reason:
                'an interface-typed field seeds the contract it resolves to',
          );
        },
      );

      test(
        'an interface implemented by two contracts is never guessed',
        () async {
          final out = await _compose(
            '$_annotationImport$_ambiguousInterfaceSource',
          );
          final single = _bodyOf(out, 'Holder single({');
          expect(
            single,
            isNot(contains('shared:')),
            reason:
                'Shared resolves to two union members, so the nullable field '
                'stays unseeded:\n$single',
          );
        },
      );

      test('the same interface with one implementor is seeded', () async {
        // The control: without the second implementor the contract resolves,
        // so the ambiguity above is what suppressed the seed.
        final source = _ambiguousInterfaceSource.replaceFirst(
          r'class $ChoiceB implements $Choice, Shared',
          r'class $ChoiceB implements $Choice',
        );
        final out = await _compose('$_annotationImport$source');
        final single = _bodyOf(out, 'Holder single({');
        expect(single, contains('shared: ChoiceAMockData.maybeSingle('));
      });
    },
  );

  group('a non-fitting mock example is ignored, not OR-ed in', () {
    String emitHinted(String type, Object? example) =>
        MockFixtureEmitter().emit(
          _node(
            className: r'$Parent',
            fields: [
              ZorphyFieldIr(
                name: 'value',
                type: type,
                mockHint: ZorphyMock(example: example),
              ),
            ],
          ),
        );
    String emitPlain(String type) => MockFixtureEmitter().emit(
      _node(
        className: r'$Parent',
        fields: [ZorphyFieldIr(name: 'value', type: type)],
      ),
    );
    test('a String example on an int field is ignored (not OR-ed in)', () {
      // collection_seeds L137: `example != null && _exampleFitsType` mutated
      // to `||` would use the non-fitting String example for the int field.
      // The original ignores it and falls back to the int type seed, so the
      // hinted emission equals the plain emission.
      expect(
        emitHinted('int', 'notAnInt'),
        emitPlain('int'),
        reason: 'a non-fitting example must be ignored, not OR-ed in',
      );
    });
  });
}
