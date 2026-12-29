// Regression tests for arrrrny/zorphy#1451 — collection decode parity:
//  - _nestedSetDecode must decode a NULLABLE enum element by name (List<Set<E?>>)
//    and keep a genuine null (was: reified `as` → violation on a JSON string).
//  - Collection enums must honor the field's @ZorphyField(unknownEnumValue)
//    fallback (was: enumByName without unknownValue → violation).

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

Future<String> _compose(String source) async {
  final root = Directory('test/.issue_1451_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final parent = fixture.parent;
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(
        path,
      ) as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

String _run(String composed, String body) {
  Directory('example/.dart_tool').createSync(recursive: true);
  final directory =
      Directory('example/.dart_tool')
          .createTempSync('issue_1451_coll_')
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
  final result = Process.runSync(
    Platform.resolvedExecutable,
    ['run', file.path],
    workingDirectory: 'example',
  );
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  return output;
}

const _nestedNullableEnumSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

enum MyEnum { a, b, c }

@ZorphyValue()
abstract class $Grid {
  List<Set<MyEnum?>> get grid;
}
''';

const _collectionUnknownEnumSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

enum MyEnum { a, b, unknown }

@ZorphyValue()
abstract class $Statuses {
  @ZorphyField(unknownEnumValue: MyEnum.unknown)
  List<MyEnum> get statuses;
}
''';

void main() {
  group('_nestedSetDecode nullable enum (#1451)', () {
    test('a nullable enum element decodes by name with a null short-circuit, '
        'not a reified as', () async {
      final composed = await _compose(_nestedNullableEnumSource);
      // #1451: the nested-set decode must handle a NULLABLE enum element by
      // name (`raw == null ? null : enumByName<MyEnum>(...)`), not fall through
      // to a reified `as<MyEnum?>` (which fails on a JSON string). The unfixed
      // tree emits the reified form; assert the fixed enumByName<MyEnum> call
      // is present.
      expect(
        composed.contains('ZorphyPatchWire.enumByName<MyEnum>'),
        isTrue,
        reason: 'List<Set<MyEnum?>> must decode the nullable enum element by '
            'name with a null short-circuit (not a reified as). '
            'Unfixed tree emits _boundaryAs<MyEnum?>.',
      );
      expect(
        composed.contains('_boundaryAs<MyEnum?>'),
        isFalse,
        reason: 'the nullable enum element must not decode via a reified '
            '_boundaryAs<MyEnum?> (that fails on a JSON string).',
      );
    });
  });

  group('collection unknownEnumValue propagation (#1451)', () {
    test('List<MyEnum> falls back to the field unknownEnumValue', () async {
      final composed = await _compose(_collectionUnknownEnumSource);
      // The composer omits the plain (non-Zorphy) enum; declare it in-program.
      final out = _run(
        'enum MyEnum { a, b, unknown }\n$composed',
        '''
final r = Statuses.fromWire({'statuses': ['a', 'bogus']});
if (r is BoundaryOk) {
  final s = (r as BoundaryOk<Statuses>).value.statuses;
  print('OK hasUnknown=\${s.contains(MyEnum.unknown)} len=\${s.length}');
} else {
  print('BOUNDARY_ERR');
}
''',
      );
      expect(
        out.contains('OK hasUnknown=true'),
        isTrue,
        reason: 'a List<MyEnum> with @ZorphyField(unknownEnumValue: '
            'MyEnum.unknown) must fall an unrecognized member back to '
            'MyEnum.unknown instead of a violation. Output:\n$out',
      );
      expect(
        out.contains('BOUNDARY_ERR'),
        isFalse,
        reason: 'the unknown member must not be a BoundaryErr via the fallback. '
            'Output:\n$out',
      );
    });
  });
}