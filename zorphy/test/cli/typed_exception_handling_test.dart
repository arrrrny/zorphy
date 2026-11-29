import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

/// Tests for issue #383 — typed exception handling in CLI services.
///
/// Each bare `catch (e)` in the CLI layer must be replaced with typed catches
/// for known failure modes plus a final `catch (e, st)` that captures the
/// stack trace, so error reporting is structured rather than swallowed.
void main() {
  group('VersionChecker typed exception handling', () {
    test('checkForUpdate reports SocketException as a network error', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: (url, {timeout}) async {
          throw const SocketException('Connection refused');
        },
      );

      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('Network error'));
    });

    test('checkForUpdate reports FormatException as a parse failure', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: (url, {timeout}) async => '{bad: data',
      );

      final result = await checker.checkForUpdate();
      expect(result.message, contains('Failed to parse'));
    });

    test('checkForUpdate reports TimeoutException distinctly', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: (url, {timeout}) async {
          throw TimeoutException('HTTP request timed out after 10 seconds');
        },
      );

      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('timed out'));
    });

    test('checkForUpdate catch-all captures the stack trace', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: (url, {timeout}) async {
          throw StateError('unexpected boom');
        },
      );

      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('Unexpected error'));
      // The stack trace must be captured and surfaced, not swallowed.
      expect(result.stackTrace, isNotNull);
      expect(result.stackTrace, isNotEmpty);
    });

    test('performUpdate reports ProcessException distinctly', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (exe, args) async {
          throw ProcessException(exe, args, 'Command not found', 127);
        },
      );

      final result = await checker.performUpdate();
      expect(result.success, isFalse);
      expect(result.message, contains('Failed to run update command'));
      expect(result.stackTrace, isNotNull);
    });

    test('performUpdate catch-all captures the stack trace', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (exe, args) async {
          throw StateError('unexpected process boom');
        },
      );

      final result = await checker.performUpdate();
      expect(result.success, isFalse);
      expect(result.stackTrace, isNotNull);
      expect(result.stackTrace, isNotEmpty);
    });

    test(
      'performUpdateAndVerify captures stack trace on verify failure',
      () async {
        var call = 0;
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          processRunner: (exe, args) async {
            call++;
            if (call == 1) {
              return ProcessResult(0, 0, 'Activated', '');
            }
            throw StateError('verify boom');
          },
        );

        final result = await checker.performUpdateAndVerify();
        expect(result.success, isTrue);
        expect(result.stackTrace, isNotNull);
        expect(result.stackTrace, isNotEmpty);
      },
    );

    test(
      'malformed response shape falls back without throwing (no bare catch)',
      () {
        final checker = VersionChecker(currentVersion: '2.0.0');
        // Both `latest` and `versions[].version` are ints, not the expected
        // map/string shapes — the old `as` casts threw and were swallowed by
        // bare catches. Type checks must handle this without crashing.
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': 42,
            'versions': [
              {'version': 42},
            ],
          },
        );
        expect(result.latestVersion, isNull);
        expect(result.updateAvailable, isFalse);
      },
    );
  });

  group('ProjectValidator typed exception handling', () {
    late Directory tempDir;
    late String tempPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('zorphy_383_test_');
      tempPath = tempDir.path;
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'unparseable source falls back to string search without crashing',
      () async {
        await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
dependencies:
  zorphy: ^2.0.0
  zorphy_annotation: ^2.0.0
''');
        final libDir = Directory('$tempPath/lib')..createSync(recursive: true);
        // A file with content that the analyzer cannot parse as Dart.
        await File(
          '${libDir.path}/broken.dart',
        ).writeAsString('@ZorphyValue() abstract class \$Broken { void {');

        final validator = ProjectValidator(projectDir: tempPath);
        final result = validator.validate();
        // The parse failure is handled by the string-search fallback: the
        // file is still detected as annotated (it contains @Zorphy).
        expect(result.filesScanned, equals(1));
        expect(
          result.findings.any((f) => f.message.contains('does not exist')),
          isTrue,
        );
      },
    );

    test('malformed pubspec is reported as a structured error', () async {
      // A pubspec with no dependencies section triggers a structured error
      // finding (exercises the typed exception handling path).
      await File('$tempPath/pubspec.yaml').writeAsString('''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
''');

      final validator = ProjectValidator(projectDir: tempPath);
      final result = validator.validate();
      expect(
        result.findings.any(
          (f) => f.message.contains('No dependencies section'),
        ),
        isTrue,
      );
    });
  });

  group('EntityCreator typed exception handling', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('zorphy_383_entity_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'create returns a structured failure with stack trace on error',
      () async {
        // Force a failure by pointing the output dir at a path that cannot be
        // created (a file where a directory is required).
        final blocker = File('${tempDir.path}/blocker')
          ..writeAsStringSync('not a dir');
        final creator = EntityCreator(baseOutputDir: '${blocker.path}/sub');

        final result = await creator.create(
          EntityConfig(name: 'Person', fields: const []),
        );
        expect(result.isSuccess, isFalse);
        expect(result.error, isNotNull);
        expect(result.stackTrace, isNotNull);
      },
    );

    test(
      'createEnum returns a structured failure with stack trace on error',
      () async {
        final blocker = File('${tempDir.path}/blocker')
          ..writeAsStringSync('not a dir');
        final creator = EntityCreator(baseOutputDir: '${blocker.path}/sub');

        final result = await creator.createEnum(
          EnumConfig(
            name: 'Color',
            outputDir: '${blocker.path}/sub',
            values: const ['RED'],
          ),
        );
        expect(result.isSuccess, isFalse);
        expect(result.error, isNotNull);
        expect(result.stackTrace, isNotNull);
      },
    );

    test(
      'addFields returns a structured failure with stack trace on error',
      () async {
        // Create an entity file whose content does not contain the class
        // definition, so _insertFields throws and the catch block is reached.
        final entityDir = Directory('${tempDir.path}/person')
          ..createSync(recursive: true);
        await File(
          '${entityDir.path}/person.dart',
        ).writeAsString('// no class definition here\n');
        final creator = EntityCreator(baseOutputDir: tempDir.path);

        final result = await creator.addFields(
          'Person',
          const [],
          outputDir: tempDir.path,
        );
        expect(result.isSuccess, isFalse);
        expect(result.error, isNotNull);
        expect(result.stackTrace, isNotNull);
      },
    );
  });
}
