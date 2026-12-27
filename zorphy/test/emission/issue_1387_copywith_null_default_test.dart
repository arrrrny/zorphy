// Tests for arrrrny/zorphy#1387: the generated `<Class>CopyWith` interface
// declared nullable parameters with an implicit `null` default, so a legitimate
// null-clearing call `model.copyWith(nullableField: null)` was flagged by
// `avoid_redundant_argument_values` (a very_good_analysis rule) — a
// false positive that told the caller to remove the `: null` that silently
// breaks the clear.
//
// The fix (issue #1387): for a CONCRETE nullable/dynamic field — one whose
// carrier uses the `_sentinel` default — the public interface now emits
// `Object? <field> = _sentinel`, matching the carrier, so the analyzer no
// longer sees a null default. Generic TYPE-PARAMETER fields (`T? staleData`)
// keep the strict `T?` interface parameter on purpose: widening them would
// reintroduce the runtime-cast hole #432 fixed and break its compile-time
// negative test, so they stay strict (documented scoping in the PR body).
//
// The carrier's three-way runtime semantics are untouched by this change
// (omitted keeps, explicit null clears, value replaces); the runtime assertions
// below guard the fix against a broken carrier.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// A concrete entity with a nullable `String` field (#1387's reported shape)
/// and non-nullable fields, so the nullable one takes the sentinel path.
const _concreteNullable =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
final class $Widget {
  final String id;
  final String? nickname;
  final int count;
  const $Widget({required this.id, this.nickname, required this.count});
}
''';

/// A generic union leaf with a nullable `T?` field (#432's shape) — the
/// type-parameter field that must stay strict in the interface.
const _genericNullable =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
sealed class $Box<T> {
  const $Box();
}

@ZorphyValue()
final class $BoxFilled<T> implements $Box<T> {
  final T? staleData;
  const $BoxFilled({this.staleData});
}
''';

/// Writes [libSource] plus [extraSources] into a throwaway package depending
/// on the real `zorphy_annotation`, analyzes it under the strict contract plus
/// `avoid_redundant_argument_values` (a very_good_analysis rule), and returns
/// the package directory.
Directory _probePackage(
  String libSource, {
  Map<String, String> extra = const {},
}) {
  final annotationRoot = Directory.current.parent.uri
      .resolve('zorphy_annotation/')
      .toFilePath();
  final probeParent = Directory('test/.issue1387_probe_$pid')
    ..createSync(recursive: true);
  final probe = probeParent.createTempSync('probe_');
  addTearDown(() {
    if (probe.existsSync()) probe.deleteSync(recursive: true);
    if (probeParent.existsSync() && probeParent.listSync().isEmpty) {
      probeParent.deleteSync();
    }
  });
  File('${probe.path}/pubspec.yaml').writeAsStringSync(
    'name: issue_1387_probe\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: $annotationRoot\n',
  );
  // The generated-code contract (strict modes + correctness lints) plus the
  // very_good_analysis rule under test. `avoid_redundant_argument_values` is a
  // built-in analyzer rule that very_good_analysis bundles; it needs no
  // dependency in the throwaway probe.
  File('${probe.path}/analysis_options.yaml').writeAsStringSync(
    'analyzer:\n'
    '  language:\n'
    '    strict-casts: true\n'
    '    strict-raw-types: true\n'
    '    strict-inference: true\n'
    'linter:\n'
    '  rules:\n'
    '    - avoid_redundant_argument_values\n'
    '    - unnecessary_cast\n'
    '    - avoid_dynamic_calls\n'
    '    - throw_in_finally\n',
  );
  Directory('${probe.path}/lib').createSync();
  File('${probe.path}/lib/emitted.dart').writeAsStringSync(
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n$libSource",
  );
  for (final entry in extra.entries) {
    File('${probe.path}/lib/${entry.key}').writeAsStringSync(entry.value);
  }
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: probe.path);
  if (pubGet.exitCode != 0) {
    fail('dart pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}');
  }
  return probe;
}

ProcessResult _run(List<String> args, {required String workingDirectory}) =>
    Process.runSync('dart', args, workingDirectory: workingDirectory);

/// Extracts the body of `abstract interface class <name>` from [emitted] so a
/// test can assert on the INTERFACE signature specifically (the carrier carries
/// the same `Object? = _sentinel`, so a bare `contains` would not distinguish
/// them).
String _interfaceBlock(String emitted, String className) {
  final start = emitted.indexOf('abstract interface class $className');
  expect(start, isNot(-1), reason: 'no $className interface in emitted code');
  final brace = emitted.indexOf('{', start);
  var depth = 0;
  var i = brace;
  for (; i < emitted.length; i++) {
    if (emitted[i] == '{') depth++;
    if (emitted[i] == '}') {
      depth--;
      if (depth == 0) break;
    }
  }
  return emitted.substring(start, i + 1);
}

Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.issue1387_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  try {
    File('${fixture.path}/nodes.dart').writeAsStringSync(source);
    final libraryPath = '${fixture.path}/nodes.dart';
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    try {
      final resolved =
          await collection
                  .contextFor(libraryPath)
                  .currentSession
                  .getResolvedLibrary(libraryPath)
              as ResolvedLibraryResult;
      return HierarchyResolver.resolveLibrary(resolved.element);
    } finally {
      await collection.dispose();
    }
  } finally {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  }
}

void main() {
  tearDownAll(() {
    final root = Directory('test/.issue1387_tmp');
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('issue #1387 — concrete nullable copyWith interface default', () {
    test(
      'emitted shape: the concrete nullable field widens to Object? = _sentinel '
      'in the interface; non-nullable and generic fields keep their shape',
      () async {
        final ir = await _resolve(_concreteNullable);
        final emitted = const ArchetypeComposer().compose(ir);

        final iface = _interfaceBlock(emitted, 'WidgetCopyWith');
        // The nullable `nickname` is sentinel-using, so the INTERFACE (not just
        // the carrier) must no longer imply a null default.
        expect(
          iface,
          contains('Object? nickname = _sentinel'),
          reason: 'the interface must carry the sentinel default for nickname',
        );
        expect(
          iface,
          isNot(contains('String? nickname')),
          reason: 'the interface must not declare a nullable nickname default',
        );
        // Non-nullable fields are untouched (minimal scope).
        expect(iface, contains('String? id'));
        expect(iface, contains('int? count'));

        // The generic T? field stays strict (the #432 boundary) — not widened.
        final ir2 = await _resolve(_genericNullable);
        final emitted2 = const ArchetypeComposer().compose(ir2);
        final iface2 = _interfaceBlock(emitted2, 'BoxFilledCopyWith<T>');
        expect(iface2, contains('T? staleData'));
        expect(iface2, isNot(contains('Object? staleData = _sentinel')));
      },
    );

    test('a consumer calling copyWith(nickname: null) analyzes clean under '
        'avoid_redundant_argument_values and clears / preserves / replaces at runtime', () async {
      final ir = await _resolve(_concreteNullable);
      final emitted = const ArchetypeComposer().compose(ir);
      final probe = _probePackage(
        emitted,
        extra: {
          'main.dart': '''
import 'emitted.dart';

void main() {
  final base = Widget.fromTrusted(id: '1', nickname: 'keep', count: 3);

  // The reported bug: null-clearing must analyze clean AND clear the field.
  final cleared = base.copyWith(nickname: null);
  if (cleared.nickname != null) {
    throw StateError('null must clear, got \${cleared.nickname}');
  }

  // Omission preserves the existing value (criterion 3).
  final kept = base.copyWith();
  if (kept.nickname != 'keep') {
    throw StateError('omission must keep, got \${kept.nickname}');
  }

  // A value replaces.
  final replaced = base.copyWith(nickname: 'new');
  if (replaced.nickname != 'new') {
    throw StateError('value must replace, got \${replaced.nickname}');
  }

  // Non-nullable fields survive a null-clearing call untouched.
  final kept2 = base.copyWith(nickname: null);
  if (kept2.id != '1' || kept2.count != 3) {
    throw StateError('non-nullable fields must keep, got '
        'id=\${kept2.id} count=\${kept2.count}');
  }

  print('RUNTIME OK');
}
''',
        },
      );
      // The acceptance gate: --fatal-infos with avoid_redundant_argument_values
      // must be clean, and the emitted library must too.
      final analyze = _run([
        'analyze',
        '--fatal-infos',
        'lib',
      ], workingDirectory: probe.path);
      expect(
        analyze.exitCode,
        0,
        reason:
            'consumer/emitted library does not analyze clean:\n'
            '${analyze.stdout}\n${analyze.stderr}',
      );
      // And the runtime semantics hold through the real generated carrier.
      final run = _run(['run', 'lib/main.dart'], workingDirectory: probe.path);
      expect(
        run.exitCode,
        0,
        reason: 'runtime probe failed:\n${run.stdout}\n${run.stderr}',
      );
      expect('${run.stdout}', contains('RUNTIME OK'));
    });
  });
}
