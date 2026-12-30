/// The zorphy_annotation mutation-scope inventory gate.
///
/// The annotation package's mutation scope is declared in
/// `zorphy_annotation/mutation-scope.xml` (issue #1598). This test makes the
/// manifest and the `lib/src` tree agree instead of trusting a stale list:
/// every non-barrel `lib/src/**/*.dart` source is registered, and every
/// registered file exists on disk. It also pins the manifest's schema version
/// and a test command (without them the shared mutation gate cannot sweep the
/// package) and refuses generated output or barrel/lib-root entries in the
/// manifest.
library;

import 'dart:io';

import 'package:test/test.dart';

/// The scope manifest, relative to the package this test runs in (the
/// zorphy_annotation package root).
const String manifestPath = 'mutation-scope.xml';

/// Generated output: emitted in place by a builder, never hand-written, so it
/// is never a mutation scope target.
final RegExp generatedPart = RegExp(r'\.(g|zfa|zorphy)\.dart$');

/// A barrel: a file whose entire content is directives (exports/imports/parts)
/// and no declarations, so mutating it grades the re-export, not behavior.
/// Barrels are excluded from the scope by design (issue #1598).
bool isBarrel(String path) {
  final file = File(path);
  if (!file.existsSync()) return false;
  final body = file
      .readAsLinesSync()
      .where((String line) => line.trim().isNotEmpty)
      .where((String line) => !line.trimLeft().startsWith('//'))
      .where(
        (String line) =>
            !line.trimLeft().startsWith('import ') &&
            !line.trimLeft().startsWith('export ') &&
            !line.trimLeft().startsWith('part '),
      )
      .toList(growable: false);
  return body.isEmpty;
}

/// Every `<file>` entry in the manifest, as written (package-relative).
Set<String> scopedTargets(String manifestXml) =>
    RegExp(r'<file>([^<]+)</file>')
        .allMatches(manifestXml)
        .map((m) => m.group(1)!.trim())
        .toSet();

/// Every non-barrel `lib/src/**/*.dart` file in this package, sorted.
List<String> nonBarrelSources() {
  final root = Directory('lib/src');
  if (!root.existsSync()) return const <String>[];
  return root
      .listSync(recursive: true)
      .whereType<File>()
      .map((File file) => file.path.replaceAll(r'\', '/'))
      .where(
        (String path) =>
            path.endsWith('.dart') && !generatedPart.hasMatch(path),
      )
      .where((String path) => !isBarrel(path))
      .toList(growable: false)
    ..sort();
}

void main() {
  group('zorphy_annotation mutation scope inventory', () {
    test('every non-barrel lib/src dart file in zorphy_annotation is registered in mutation-scope.xml', () {
      final manifest = File(manifestPath);
      if (!manifest.existsSync()) {
        fail(
          '$manifestPath is missing, so no lib/src source is registered — '
          'create it listing every non-barrel lib/src file (RED-first: this '
          'is the failure before the manifest exists).',
        );
      }
      final scoped = scopedTargets(manifest.readAsStringSync());
      final missing = nonBarrelSources()
          .where((String path) => !scoped.contains(path))
          .toList(growable: false);

      expect(
        missing,
        isEmpty,
        reason:
            'A hand-written non-barrel lib/src source must be added to '
            '$manifestPath in the PR that lands it, or it is never graded:\n'
            '${missing.join('\n')}',
      );
    });

    test('every file listed in mutation-scope.xml exists on disk', () {
      final manifest = File(manifestPath);
      if (!manifest.existsSync()) {
        fail('$manifestPath is missing, so it cannot name existing files.');
      }
      final scoped = scopedTargets(manifest.readAsStringSync());
      final missing = scoped
          .where((String path) => !File(path).existsSync())
          .toList(growable: false);

      expect(
        missing,
        isEmpty,
        reason:
            'A manifest entry that names nothing on disk asserts coverage of '
            'nothing — delete it; a renamed file needs its new path, not a '
            'stale one:\n${missing.join('\n')}',
      );
    });

    test('the manifest pins the schema version and a test command', () {
      final manifest = File(manifestPath);
      if (!manifest.existsSync()) {
        fail('$manifestPath is missing.');
      }
      final xml = manifest.readAsStringSync();

      expect(
        RegExp(r'<mutations version="([^"]+)">').firstMatch(xml)?.group(1),
        '1.2',
        reason:
            '$manifestPath must pin `<mutations version="1.2">`: it is the '
            'schema the shared mutation gate reads.',
      );
      expect(
        RegExp(r'<command group="test"').hasMatch(xml),
        isTrue,
        reason:
            '$manifestPath declares no `<command group="test">`, so the '
            'gate cannot grade its mutants.',
      );
    });

    test('no generated output is listed in the manifest', () {
      final manifest = File(manifestPath);
      if (!manifest.existsSync()) {
        fail('$manifestPath is missing.');
      }
      final leaked = scopedTargets(manifest.readAsStringSync())
          .where(generatedPart.hasMatch)
          .toList(growable: false);

      expect(
        leaked,
        isEmpty,
        reason:
            'Generated `*.zorphy.dart` / `*.g.dart` / `*.zfa.dart` output is '
            'emitted boilerplate: mutating it grades the generator. Cover it '
            'with its emitted contract suite instead:\n${leaked.join('\n')}',
      );
    });

    test('the manifest lists only non-barrel lib/src sources', () {
      final manifest = File(manifestPath);
      if (!manifest.existsSync()) {
        fail('$manifestPath is missing.');
      }
      final entries =
          scopedTargets(manifest.readAsStringSync())
              .where((String path) => !generatedPart.hasMatch(path))
              .toList(growable: false)
            ..sort();

      final offTree = entries
          .where((String path) => !path.startsWith('lib/src/'))
          .toList(growable: false);
      final barrels = entries
          .where((String path) => isBarrel(path))
          .toList(growable: false);

      expect(
        offTree,
        isEmpty,
        reason:
            'The annotation scope is the runtime lib/src tree; a manifest entry '
            'outside it (a lib-root barrel or a parent entry) is not a runtime '
            'source:\n${offTree.join('\n')}',
      );
      expect(
        barrels,
        isEmpty,
        reason:
            'Pure barrel exports are excluded from the scope (issue #1598); a '
            'barrel listed here is a manifest that grades a re-export, not '
            'behavior:\n${barrels.join('\n')}',
      );
    });
  });
}
