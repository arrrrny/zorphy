// Regression tests for arrrrny/zorphy#432: a nullable GENERIC field's
// `copyWith` must reject values outside `T?` at COMPILE time while keeping the
// sentinel's three-way semantics (omitted = keep, explicit `null` = clear,
// value = replace).
//
// The old shape — `Object? staleData = _sentinel` plus `staleData as T?` —
// compiled `copyWith(staleData: 'wrong')` on a `Failed<int>` and threw a
// `TypeError` only at runtime. The emitter now splits `copyWith` into a public
// `abstract interface class <Class>CopyWith<T>` (strictly typed parameters)
// and a private `_<Class>CopyWith<T>` carrier whose `call` widens them to
// `Object? = _sentinel` via a valid contravariant override. The getter shape
// keeps `target.copyWith(field: …)` call sites — including the patch emitter's
// — compiling unchanged.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import '../support/probe_analysis_options.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// The issue's reproduction shape: a generic union whose failed variant holds
/// a nullable `T? staleData`.
const _asyncSlice =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
sealed class $AsyncSlice<T> {
  const $AsyncSlice();
}

@ZorphyValue()
final class $AsyncSliceLoading<T> implements $AsyncSlice<T> {
  const $AsyncSliceLoading();
}

@ZorphyValue()
final class $AsyncSliceFailed<T> implements $AsyncSlice<T> {
  final String failure;
  final T? staleData;
  const $AsyncSliceFailed({required this.failure, this.staleData});
}
''';

Future<PolymorphicIr> _resolve(Map<String, String> sources) async {
  final root = Directory('test/.issue_432_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  try {
    for (final entry in sources.entries) {
      File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
    }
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

/// Writes [libSource] plus [extraSources] into a throwaway package depending
/// on the real `zorphy_annotation`, runs `dart pub get`, and returns the
/// package directory (the caller analyzes/runs files inside it).
Directory _probePackage(
  String libSource, {
  Map<String, String> extra = const {},
}) {
  final annotationRoot = Directory.current.parent.uri
      .resolve('zorphy_annotation/')
      .toFilePath();
  final probeParent = Directory('test/.issue_432_probe_$pid')
    ..createSync(recursive: true);
  final probe = probeParent.createTempSync('probe_');
  addTearDown(() {
    if (probe.existsSync()) probe.deleteSync(recursive: true);
    if (probeParent.existsSync() && probeParent.listSync().isEmpty) {
      probeParent.deleteSync();
    }
  });
  File('${probe.path}/pubspec.yaml').writeAsStringSync(
    'name: issue_432_probe\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: $annotationRoot\n',
  );
  writeProbeAnalysisOptions(probe.path);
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

void main() {
  tearDownAll(() {
    final root = Directory('test/.issue_432_tmp');
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('issue #432 — typed copyWith parameters', () {
    test(
      'emitted shape: public interface + private carrier + getter',
      () async {
        final ir = await _resolve({'nodes.dart': _asyncSlice});
        final emitted = const ArchetypeComposer().compose(ir);

        // The public interface types the nullable generic parameter strictly.
        expect(
          emitted,
          contains('abstract interface class AsyncSliceFailedCopyWith<T>'),
        );
        expect(emitted, contains('AsyncSliceFailed<T> call({'));
        expect(
          emitted,
          contains('T? staleData'),
          reason: 'the public interface must type the param as T?, not Object?',
        );
        // The private carrier widens it for the sentinel default.
        expect(emitted, contains('final class _AsyncSliceFailedCopyWith<T>'));
        expect(emitted, contains('implements AsyncSliceFailedCopyWith<T>'));
        expect(emitted, contains('Object? staleData = _sentinel'));
        expect(emitted, contains('staleData as T?'));
        // The leaf exposes a getter, so `target.copyWith(...)` still compiles.
        expect(emitted, contains('AsyncSliceFailedCopyWith<T> get copyWith'));
        expect(emitted, contains('_AsyncSliceFailedCopyWith<T>(this)'));
      },
    );

    test('the emitted library compiles under --fatal-infos', () async {
      final ir = await _resolve({'nodes.dart': _asyncSlice});
      final emitted = const ArchetypeComposer().compose(ir);
      final probe = _probePackage(emitted);
      final analyze = _run([
        'analyze',
        '--fatal-infos',
        'lib/emitted.dart',
      ], workingDirectory: probe.path);
      expect(
        analyze.exitCode,
        0,
        reason:
            'emitted source does not analyze:\n${analyze.stdout}\n${analyze.stderr}',
      );
    });

    test(
      'runtime: omitted keeps, explicit null clears, value replaces',
      () async {
        final ir = await _resolve({'nodes.dart': _asyncSlice});
        final emitted = const ArchetypeComposer().compose(ir);
        final probe = _probePackage(
          emitted,
          extra: {
            'main.dart': '''
import 'emitted.dart';

void main() {
  final orig = AsyncSliceFailed<int>.fromTrusted(
    failure: 'network',
    staleData: 1,
  );
  final kept = orig.copyWith();
  if (kept.staleData != 1) {
    throw StateError('omitted must keep, got \${kept.staleData}');
  }
  final cleared = orig.copyWith(staleData: null);
  if (cleared.staleData != null) {
    throw StateError('explicit null must clear, got \${cleared.staleData}');
  }
  final replaced = orig.copyWith(staleData: 99);
  if (replaced.staleData != 99) {
    throw StateError('value must replace, got \${replaced.staleData}');
  }
  final failureKept = orig.copyWith(staleData: 5);
  if (failureKept.failure != 'network') {
    throw StateError('non-nullable field must keep, got \${failureKept.failure}');
  }

  // A nullable type argument behaves identically.
  final origN = AsyncSliceFailed<int?>.fromTrusted(failure: 'x', staleData: 5);
  if (origN.copyWith().staleData != 5) throw StateError('T=int? keep');
  if (origN.copyWith(staleData: null).staleData != null) {
    throw StateError('T=int? clear');
  }
  if (origN.copyWith(staleData: 42).staleData != 42) {
    throw StateError('T=int? replace');
  }
  print('RUNTIME OK');
}
''',
          },
        );
        final run = _run([
          'run',
          'lib/main.dart',
        ], workingDirectory: probe.path);
        expect(
          run.exitCode,
          0,
          reason: 'runtime probe failed:\n${run.stdout}\n${run.stderr}',
        );
        expect('${run.stdout}', contains('RUNTIME OK'));
      },
    );

    test(
      'compile-time negative: copyWith(staleData: "wrong") is an error',
      () async {
        final ir = await _resolve({'nodes.dart': _asyncSlice});
        final emitted = const ArchetypeComposer().compose(ir);
        final probe = _probePackage(
          emitted,
          extra: {
            'main.dart': '''
import 'emitted.dart';

void main() {
  final orig = AsyncSliceFailed<int>.fromTrusted(
    failure: 'network',
    staleData: 1,
  );
  final bad = orig.copyWith(staleData: 'wrong');
  print(bad);
}
''',
          },
        );
        final analyze = _run([
          'analyze',
          '--fatal-infos',
          'lib/main.dart',
        ], workingDirectory: probe.path);
        expect(
          analyze.exitCode,
          isNonZero,
          reason:
              'the invalid call must be a compile-time error, but analyze passed:\n${analyze.stdout}',
        );
        expect(
          '${analyze.stdout}\n${analyze.stderr}',
          contains('argument_type_not_assignable'),
          reason:
              'expected argument_type_not_assignable, got:\n${analyze.stdout}',
        );
      },
    );

    test(
      'a model named <Other>CopyWith is refused at generation (#436)',
      () async {
        // A leaf `$Task` emits a top-level `TaskCopyWith` interface; a sibling
        // model `$TaskCopyWith` cleans to the SAME name, so the library would
        // fail `duplicate_definition`. Generation must refuse loudly instead of
        // emitting a non-compiling library.
        const collisionFixture =
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Task {
  final String title;
  const $Task({required this.title});
}

@ZorphyValue()
final class $TaskCopyWith {
  final int n;
  const $TaskCopyWith({required this.n});
}
''';
        final ir = await _resolve({'nodes.dart': collisionFixture});
        expect(
          () => const ArchetypeComposer().compose(ir),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('TaskCopyWith'),
            ),
          ),
        );
      },
    );
  });

  group('issue #433 — plain dynamic copyWith clear vs keep', () {
    // A plain `dynamic` field has `isNullable == false` but admits null. The
    // carrier must give it the sentinel three-way semantics: an explicit
    // `null` CLEARS the field, an omitted argument KEEPS it, a value
    // replaces it. Exercised at runtime through the real emitted carrier.
    const dynamicPayload =
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Doc {
  final String id;
  final dynamic payload;
  const $Doc({required this.id, required this.payload});
}
''';

    test(
      'runtime: explicit null clears, omitted keeps, value replaces',
      () async {
        final ir = await _resolve({'nodes.dart': dynamicPayload});
        final emitted = const ArchetypeComposer().compose(ir);
        final probe = _probePackage(
          emitted,
          extra: {
            'main.dart': '''
import 'emitted.dart';

void main() {
  final orig = Doc.fromTrusted(id: 'd1', payload: 'hello');

  // Omitted argument keeps the current value.
  final kept = orig.copyWith();
  if (kept.payload != 'hello') {
    throw StateError('omitted must keep, got \${kept.payload}');
  }

  // Explicit null clears the field (the #433 contract).
  final cleared = orig.copyWith(payload: null);
  if (cleared.payload != null) {
    throw StateError('explicit null must clear, got \${cleared.payload}');
  }

  // A non-null value replaces it.
  final replaced = orig.copyWith(payload: 42);
  if (replaced.payload != 42) {
    throw StateError('value must replace, got \${replaced.payload}');
  }

  // The non-dynamic field is untouched by the change.
  if (cleared.id != 'd1') {
    throw StateError('non-dynamic field must keep, got \${cleared.id}');
  }
  print('RUNTIME OK');
}
''',
          },
        );
        final run = _run([
          'run',
          'lib/main.dart',
        ], workingDirectory: probe.path);
        expect(
          run.exitCode,
          0,
          reason: 'runtime probe failed:\n${run.stdout}\n${run.stderr}',
        );
        expect('${run.stdout}', contains('RUNTIME OK'));
      },
    );

    test('emitted carrier gives dynamic the sentinel default', () async {
      final ir = await _resolve({'nodes.dart': dynamicPayload});
      final emitted = const ArchetypeComposer().compose(ir);
      // The carrier parameter carries the sentinel default and the
      // `identical(..., _sentinel)` three-way guard — not the plain
      // `== null ? keep` form that silently dropped the clear.
      expect(emitted, contains('Object? payload = _sentinel'));
      expect(emitted, contains('_zorphyCopyWithIdentical(payload, _sentinel)'));
    });

    test(
      'a field named `identical` compiles and keeps sentinel semantics',
      () async {
        // A plain `dynamic` field literally named `identical` widens the
        // carrier parameter to `Object? identical`, which shadows the
        // `identical` function from dart:core. The identity test must route
        // through the unshadowable top-level helper so the generated library
        // still compiles (review finding on #435).
        const identicalField =
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Widget {
  final String id;
  final dynamic identical;
  const $Widget({required this.id, required this.identical});
}
''';
        final ir = await _resolve({'nodes.dart': identicalField});
        final emitted = const ArchetypeComposer().compose(ir);
        // The unshadowable helper is emitted and used; the bare, shadowable
        // `identical(identical, …)` form is gone.
        expect(emitted, contains('_zorphyCopyWithIdentical'));
        expect(emitted, isNot(contains('identical(identical, _sentinel)')));

        final probe = _probePackage(
          emitted,
          extra: {
            'main.dart': '''
import 'emitted.dart';

void main() {
  final orig = Widget.fromTrusted(id: 'w1', identical: 'keep-me');

  // Omitted keeps.
  if (orig.copyWith().identical != 'keep-me') {
    throw StateError('omitted must keep');
  }
  // Explicit null clears.
  if (orig.copyWith(identical: null).identical != null) {
    throw StateError('explicit null must clear');
  }
  // A value replaces.
  if (orig.copyWith(identical: 7).identical != 7) {
    throw StateError('value must replace');
  }
  print('RUNTIME OK');
}
''',
          },
        );
        final run = _run([
          'run',
          'lib/main.dart',
        ], workingDirectory: probe.path);
        expect(
          run.exitCode,
          0,
          reason: 'runtime probe failed:\n${run.stdout}\n${run.stderr}',
        );
        expect('${run.stdout}', contains('RUNTIME OK'));
      },
    );
  });

  group('issue #435 — sentinel declaration follows effective leaf fields', () {
    // `needsSentinel` must inspect each emitted leaf's EFFECTIVE field set
    // after same-name overrides, not every ancestor declaration. A nullable
    // ancestor field overridden by a non-nullable leaf field is used by NO
    // carrier, so emitting `_sentinel` for it leaves an `unused_element`
    // warning in the generated library (review finding on #435).
    const overriddenNullable =
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Record {
  String get id;
  String? get note;
}

@ZorphyEntity(principalKey: #id)
final class \$TextRecord extends \$Record {
  final String note;
  const \$TextRecord({required this.id, required this.note});
}
''';

    test(
      'an overridden nullable field does not force the sentinel declaration',
      () async {
        final ir = await _resolve({'nodes.dart': overriddenNullable});
        final emitted = const ArchetypeComposer().compose(ir);
        // No effective field is nullable/dynamic once the leaf overrides
        // `note` with a non-nullable String, so the sentinel is not declared.
        expect(
          emitted,
          isNot(contains('_ZorphyCopyWithSentinel')),
          reason: 'an overridden nullable field must not emit the sentinel',
        );
        // And the library still compiles clean (no unused_element).
        final probe = _probePackage(emitted);
        final analyze = _run([
          'analyze',
          '--fatal-infos',
          'lib/emitted.dart',
        ], workingDirectory: probe.path);
        expect(
          analyze.exitCode,
          0,
          reason: 'analyze failed:\n${analyze.stdout}\n${analyze.stderr}',
        );
      },
    );

    test('an unoverridden nullable field still emits the sentinel', () async {
      const keptNullable =
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Record {
  String get id;
  String? get note;
}

@ZorphyEntity(principalKey: #id)
final class \$TextRecord extends \$Record {
  final String body;
  const \$TextRecord({required this.id, this.note, required this.body});
}
''';
      final ir = await _resolve({'nodes.dart': keptNullable});
      final emitted = const ArchetypeComposer().compose(ir);
      expect(emitted, contains('_ZorphyCopyWithSentinel'));
    });
  });
}
