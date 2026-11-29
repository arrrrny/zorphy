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
      expect(intermediate, contains('final class Intermediate extends Shape'));
      expect(intermediate, contains('required this.color'));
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
      final annotationRoot = Directory.current.parent.uri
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
      // root there — the leaf in the other library extends it.
      expect(base, contains('final class Shape implements ZorphyValueBase'));
    });
  });
}
