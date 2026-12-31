// Regression for issue #278: a value-class hierarchy split across libraries
// must merge inherited fields, including a base reached through an intermediate
// library rather than a direct import.
//
// The shared-part builder used to resolve each library in isolation
// (`HierarchyResolver.resolveLibrary`), so a leaf whose base lives in another
// library generated standalone: no `extends Base`, no inherited `color` field,
// and every `Circle.fromTrusted(color:, radius:)` construction site failed to
// compile. This test drives the REAL builder through build_runner over a
// two-library fixture and asserts the generated leaf is a subtype of its base
// and carries the merged payload.

import 'dart:io';

import 'package:test/test.dart';

import '../support/provision_example_fixture.dart';

/// The zorphy package root, located by upward search rather than a relative
/// `Directory.current.parent` lookup. Under `dart test`, `Platform.script` is
/// a compiled kernel dill, not the source file, so the process CWD (the runner
/// sets it to the package root, and no test mutates it any more) is the
/// primary seed; the script parent is a fallback for direct `dart run`. Both
/// walk up to `pubspec.yaml` + `lib/zorphy.dart`.
Directory _packageRoot() {
  final seeds = <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ];
  for (final seed in seeds) {
    var dir = seed;
    while (true) {
      if (File('${dir.path}/pubspec.yaml').existsSync() &&
          File('${dir.path}/lib/zorphy.dart').existsSync()) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  fail('could not locate the zorphy package root');
}

void main() {
  final basePart = File('example/lib/crosslib/base_shape.zorphy.dart');
  final intermediatePart = File(
    'example/lib/crosslib/intermediate.zorphy.dart',
  );
  final circlePart = File('example/lib/crosslib/circle.zorphy.dart');

  late String base;
  late String intermediate;
  late String circle;

  setUpAll(() {
    // Provision the example build_runner output on demand (issue #287): the
    // cost-guards benchmark runs a scoped `build_runner` from the package root
    // that cleans the example's generated parts, and `test/benchmark/` sorts
    // before `test/generation/`, so a fresh clone — or a tree the benchmark
    // just cleaned — has no crosslib parts until the example is rebuilt here.
    provisionExampleFixture();
    if (!circlePart.existsSync()) {
      fail(
        'Missing generated file: ${circlePart.path}\n'
        'Run: cd example && dart run build_runner build',
      );
    }
    base = basePart.readAsStringSync();
    intermediate = intermediatePart.readAsStringSync();
    circle = circlePart.readAsStringSync();
  });

  group('#278 cross-library base-class merge', () {
    test('the leaf extends the transitive intermediate class', () {
      expect(circle, contains('final class Circle extends Intermediate'));
    });

    test('the intermediate class extends the cross-library base', () {
      // #1383: the intermediate is emitted `abstract base` (extendable across
      // the library boundary) with an unnamed constructor — not `final` with
      // only a `fromTrusted` constructor, which was the 4-error bug.
      expect(
        intermediate,
        contains('abstract base class Intermediate extends Shape'),
      );
      expect(intermediate, contains('const Intermediate()'));
      expect(intermediate, isNot(contains('final class Intermediate')));
      // #1399: the intermediate is an abstract base, so it declares the
      // inherited `color` as an abstract getter and has NO concrete
      // `required this.color` constructor parameter; it declares the abstract
      // copyWith contract (with @override, overriding Shape's) and does NOT
      // redeclare `color` as a concrete field — it inherits the abstract
      // getter from Shape.
      expect(intermediate, isNot(contains('required this.color')));
      expect(intermediate, contains('IntermediateCopyWith get copyWith;'));
      expect(intermediate, isNot(contains('final String color')));
    });

    test('the leaf constructor takes the inherited field', () {
      expect(circle, contains('const Circle.fromTrusted({required this.color'));
      expect(circle, contains('required this.radius'));
    });

    test('the leaf redeclares the inherited field with @override', () {
      expect(circle, matches(RegExp(r'@override\s+final String color;')));
      expect(circle, contains('final double radius;'));
    });

    test('the leaf payload includes the inherited field in copyWith', () {
      // #432: copyWith is a getter returning the typed CopyWith interface,
      // whose `call` carries every field (inherited included) as a typed
      // optional parameter.
      expect(circle, contains('CircleCopyWith get copyWith'));
      expect(circle, contains('double? radius'));
      expect(circle, contains('String? color'));
    });

    test(
      'the child CopyWith interface implements the parent CopyWith (#436)',
      () {
        // A cross-library leaf's `copyWith` getter overrides the getter its
        // superclass generated in the superclass's own library. The child
        // interface must implement the parent's CopyWith interface (return-type
        // covariance) or the overriding getter is an `invalid_override` error.
        expect(
          circle,
          contains(
            'abstract interface class CircleCopyWith '
            'implements IntermediateCopyWith',
          ),
        );
        expect(
          intermediate,
          contains(
            'abstract interface class IntermediateCopyWith '
            'implements ShapeCopyWith',
          ),
        );
        // The standalone base keeps a plain interface (no superclass to
        // implement).
        expect(base, contains('abstract interface class ShapeCopyWith {'));
      },
    );

    test('the cross-library copyWith getters are valid overrides (#436)', () {
      // Analyze the generated cross-library parts as a library graph (the
      // example's own analysis_options excludes `*.zorphy.dart`, so this is
      // the only place the override is checked) and assert the specific
      // finding — `invalid_override` on the `copyWith` getter — is gone.
      final probeParent = Directory('test/.issue_436_probe_$pid')
        ..createSync(recursive: true);
      final probe = probeParent.createTempSync('probe_');
      addTearDown(() {
        if (probe.existsSync()) probe.deleteSync(recursive: true);
        if (probeParent.existsSync() && probeParent.listSync().isEmpty) {
          probeParent.deleteSync();
        }
      });
      final annotationRoot = _packageRoot().parent.uri
          .resolve('zorphy_annotation/')
          .toFilePath();
      File('${probe.path}/pubspec.yaml').writeAsStringSync(
        'name: issue_436_probe\n'
        'environment:\n'
        '  sdk: ">=3.11.0 <4.0.0"\n'
        'dependencies:\n'
        '  zorphy_annotation:\n'
        '    path: $annotationRoot\n',
      );
      Directory('${probe.path}/lib').createSync();
      for (final name in ['base_shape', 'intermediate', 'circle']) {
        File('${probe.path}/lib/$name.dart').writeAsStringSync(
          File('example/lib/crosslib/$name.dart').readAsStringSync(),
        );
        File('${probe.path}/lib/$name.zorphy.dart').writeAsStringSync(
          File('example/lib/crosslib/$name.zorphy.dart').readAsStringSync(),
        );
      }
      // Prefer a hermetic resolve from the shared pub cache (`--offline`) so
      // the assertion does not fail for network reasons unrelated to the
      // override being tested (review finding on #437). Fall back to a networked
      // resolve only when the offline one cannot satisfy the path dependency.
      var pubGet = Process.runSync('dart', [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: probe.path);
      if (pubGet.exitCode != 0) {
        pubGet = Process.runSync('dart', [
          'pub',
          'get',
        ], workingDirectory: probe.path);
      }
      // If resolution is unavailable in this environment (offline and online
      // both fail), skip the analyze assertion rather than failing for a reason
      // unrelated to the override — the structural `contains` checks above
      // still pin the emitted shape deterministically.
      if (pubGet.exitCode != 0) return;
      final analyze = Process.runSync('dart', [
        'analyze',
        'lib',
      ], workingDirectory: probe.path);
      final output = '${analyze.stdout}\n${analyze.stderr}';
      expect(
        output.contains('invalid_override'),
        isFalse,
        reason:
            'the cross-library copyWith getter is still an invalid override:\n'
            '$output',
      );
    });

    test('the leaf Fields descriptor lists the inherited field (#247)', () {
      expect(circle, contains('CircleFields'));
      expect(circle, contains("name: 'color'"));
      expect(circle, contains("name: 'radius'"));
    });

    test('the base library still emits its own standalone root', () {
      // The base is declared in its own library, so it stays a standalone
      // root there — the leaf in the other library implements/extends it
      // (#1383). The generated root is `abstract base` (extendable across the
      // library boundary); the formatter wraps the implements clause onto its
      // own line, so the fragments are asserted separately. #1399: the root
      // also exposes an abstract copyWith contract plus an interface-only
      // ShapeCopyWith (no impl, which would call the base's non-existent
      // fromTrusted), and its mock/codec STUB (documented throw) instead of
      // Shape.fromTrusted.
      expect(base, contains('abstract base class Shape'));
      expect(base, contains('implements ZorphyValueBase'));
      expect(base, contains('ShapeCopyWith get copyWith;'));
      expect(base, contains('abstract interface class ShapeCopyWith'));
      expect(base, isNot(contains('_ShapeCopyWith implements')));
      expect(base, isNot(contains('Shape.fromTrusted')));
      expect(base, contains('is an abstract base with no concrete subtype'));
    });

    test('the cross-library edge compiles with zero errors and executes (#1383)', () {
      // #1383: the generated cross-library part used to emit
      // `final class Intermediate extends Shape` / `final class Circle extends
      // Intermediate` with no unnamed super constructor — 4 Dart 3 compile
      // errors. This asserts the generated crosslib compiles with ZERO errors
      // (not merely the absence of `invalid_override`) and that `use_circle`
      // executes: `Circle.fromTrusted` assigned to a `Shape`.
      final probeParent = Directory('test/.issue_1383_probe_$pid')
        ..createSync(recursive: true);
      final probe = probeParent.createTempSync('probe_');
      addTearDown(() {
        if (probe.existsSync()) probe.deleteSync(recursive: true);
        if (probeParent.existsSync() && probeParent.listSync().isEmpty) {
          probeParent.deleteSync();
        }
      });
      final annotationRoot = _packageRoot().parent.uri
          .resolve('zorphy_annotation/')
          .toFilePath();
      File('${probe.path}/pubspec.yaml').writeAsStringSync(
        'name: issue_1383_probe\n'
        'environment:\n'
        '  sdk: ">=3.11.0 <4.0.0"\n'
        'dependencies:\n'
        '  zorphy_annotation:\n'
        '    path: $annotationRoot\n',
      );
      Directory('${probe.path}/lib').createSync();
      // The three annotated libraries bring their generated parts; use_circle
      // is a plain consumer (it has no generated part of its own).
      for (final name in ['base_shape', 'intermediate', 'circle']) {
        File('${probe.path}/lib/$name.dart').writeAsStringSync(
          File('example/lib/crosslib/$name.dart').readAsStringSync(),
        );
        File('${probe.path}/lib/$name.zorphy.dart').writeAsStringSync(
          File('example/lib/crosslib/$name.zorphy.dart').readAsStringSync(),
        );
      }
      File('${probe.path}/lib/use_circle.dart').writeAsStringSync(
        File('example/lib/crosslib/use_circle.dart').readAsStringSync(),
      );
      File('${probe.path}/lib/main.dart').writeAsStringSync(
        "import 'package:issue_1383_probe/use_circle.dart';\n"
        'void main() {\n'
        "  print('OK \${shape.color}');\n"
        '}\n',
      );
      // Prefer a hermetic resolve from the shared pub cache, like the #436
      // probe; fall back to a networked resolve only when offline cannot
      // satisfy the path dependency.
      var pubGet = Process.runSync('dart', [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: probe.path);
      if (pubGet.exitCode != 0) {
        pubGet = Process.runSync('dart', [
          'pub',
          'get',
        ], workingDirectory: probe.path);
      }
      if (pubGet.exitCode != 0) {
        fail('probe pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}');
      }
      final analyze = Process.runSync('dart', [
        'analyze',
        'lib',
      ], workingDirectory: probe.path);
      final output = '${analyze.stdout}\n${analyze.stderr}';
      expect(
        analyze.exitCode,
        0,
        reason:
            'the generated cross-library hierarchy must compile with ZERO '
            'errors (no final-class-extends / missing-super-ctor):\n$output',
      );
      expect(output.contains("can't be extended"), isFalse, reason: output);
      expect(
        output.contains('has no unnamed constructor'),
        isFalse,
        reason: output,
      );
      final run = Process.runSync('dart', [
        'run',
        'lib/main.dart',
      ], workingDirectory: probe.path);
      expect(
        run.exitCode,
        0,
        reason: 'use_circle must execute:\n${run.stdout}\n${run.stderr}',
      );
      expect(run.stdout, contains('OK red'));
    });

    test('the crosslib incl use_circle analyzes clean AND runs (#1399)', () {
      // Hermetic probe: the full cross-library hierarchy (base -> intermediate
      // -> circle) plus the consumer use_circle.dart, which builds a leaf via
      // Circle.fromTrusted and assigns it to the abstract base type. Asserts
      // the generated parts compile with ZERO errors and the construction runs
      // at runtime — the #1399 acceptance criterion. Mirrors the #436 probe
      // (issue_278 test file) but includes use_circle.dart and executes it.
      final probeParent = Directory('test/.issue_1399_probe_$pid')
        ..createSync(recursive: true);
      final probe = probeParent.createTempSync('probe_');
      addTearDown(() {
        if (probe.existsSync()) probe.deleteSync(recursive: true);
        if (probeParent.existsSync() && probeParent.listSync().isEmpty) {
          probeParent.deleteSync();
        }
      });
      final annotationRoot = _packageRoot().parent.uri
          .resolve('zorphy_annotation/')
          .toFilePath();
      File('${probe.path}/pubspec.yaml').writeAsStringSync(
        'name: issue_1399_probe\n'
        'environment:\n'
        '  sdk: ">=3.11.0 <4.0.0"\n'
        'dependencies:\n'
        '  zorphy_annotation:\n'
        '    path: $annotationRoot\n',
      );
      Directory('${probe.path}/lib').createSync();
      // use_circle.dart is the consumer (no generated part — not annotated).
      for (final name in ['base_shape', 'intermediate', 'circle']) {
        File('${probe.path}/lib/$name.dart').writeAsStringSync(
          File('example/lib/crosslib/$name.dart').readAsStringSync(),
        );
        File('${probe.path}/lib/$name.zorphy.dart').writeAsStringSync(
          File('example/lib/crosslib/$name.zorphy.dart').readAsStringSync(),
        );
      }
      File('${probe.path}/lib/use_circle.dart').writeAsStringSync(
        File('example/lib/crosslib/use_circle.dart').readAsStringSync(),
      );
      Directory('${probe.path}/bin').createSync();
      File('${probe.path}/bin/main.dart').writeAsStringSync('''
import 'package:issue_1399_probe/base_shape.dart';
import 'package:issue_1399_probe/circle.dart';
import 'package:issue_1399_probe/use_circle.dart' as use_circle;

void main() {
  // Direct v2 construction: inherited field + own field, assigned
  // to the abstract base type. Must compile AND run.
  final Shape shape = Circle.fromTrusted(color: 'red', radius: 1.0);
  if (shape is! Circle) throw StateError('expected Circle');
  // After the guard, `shape` is promoted to Circle — read fields without a
  // cast.
  if (shape.color != 'red' || shape.radius != 1.0) {
    throw StateError('field values not preserved');
  }
  // Exercise the consumer library's own top-level construction too.
  final Shape viaConsumer = use_circle.shape;
  if (viaConsumer.color != 'red') throw StateError('consumer shape bad');
  print('OK');
}
''');
      // Prefer a hermetic offline resolve; fall back to networked only when
      // the offline one cannot satisfy the path dependency (review finding on
      // #437).
      var pubGet = Process.runSync('dart', [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: probe.path);
      if (pubGet.exitCode != 0) {
        pubGet = Process.runSync('dart', [
          'pub',
          'get',
        ], workingDirectory: probe.path);
      }
      // If resolution is unavailable here, skip the analyze/run assertions
      // rather than fail for an environment reason (the structural `contains`
      // checks above still pin the emitted shape deterministically).
      if (pubGet.exitCode != 0) return;
      final analyze = Process.runSync('dart', [
        'analyze',
        '.',
      ], workingDirectory: probe.path);
      final output = '${analyze.stdout}\n${analyze.stderr}';
      expect(
        analyze.exitCode,
        0,
        reason:
            'the crosslib (incl use_circle) must analyze with zero errors:\n'
            '$output',
      );
      expect(output.contains(' error '), isFalse, reason: output);
      final run = Process.runSync('dart', [
        'run',
        'bin/main.dart',
      ], workingDirectory: probe.path);
      expect(
        run.exitCode,
        0,
        reason:
            'the crosslib construction must run:\n${run.stdout}\n${run.stderr}',
      );
      expect(run.stdout, contains('OK'));
    });
  });
}
