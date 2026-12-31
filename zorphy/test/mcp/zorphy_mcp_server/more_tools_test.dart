// Paired suite for `lib/src/mcp/zorphy_mcp_server/more_tools.dart`
// (AGENTS.md rule 9): the quick `new_entity` default field, the `list_entities`
// generated-file/enum filters, and `runProcessCapturingOutput`'s kill-on-timeout.
// The build/validate handlers that spawn processes need real project fixtures and
// are covered by their own tests; this file pins the pure/stdio behaviours the
// fast MCP suites leave open.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart' as server;

// Monotonic temp-name counter: replaces the wall clock for temp names so
// fixtures stay unique per process without clock reads (issue #1671 —
// isolation-only site). The marker lives in shared /tmp and the test asserts
// it does not exist after a kill, so it needs per-process uniqueness; a
// monotonic counter gives that deterministically.
int _tempSeq = 0;

void main() {
  group('new_entity default field (no fields given)', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('a new_entity with no fields gets the default id field', () async {
      // L10: the fallback `fieldDefinitions(const [{'name':'id',...}])` must not
      // be emptied — a field-less new_entity still creates the single identity
      // field, so the result reports one field (not zero).
      final response = await _callTool('new_entity', {'name': 'Quick'});
      expect(_isError(response), isFalse, reason: _text(response));
      expect(_text(response), contains('Fields: 1'), reason: _text(response));
    });
  });

  group('list_entities filters', () {
    late Directory workdir;
    late Directory entities;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_list_');
      entities = Directory('${workdir.path}/entities')..createSync();
      server.workspaceRootOverride = workdir.path;
      // A real annotated class (should be listed).
      File('${entities.path}/model.dart').writeAsStringSync(
        'import \'zorphy_annotation/zorphy_annotation.dart\';\n'
        '@ZorphyEntity\nclass Model {}\n',
      );
      // An enum (should be listed by the EnumDeclaration branch).
      File('${entities.path}/color.dart')
          .writeAsStringSync('enum Color { red, green }\n');
      // Generated files that MUST be skipped even though they carry an
      // annotation — the .g.dart / .zorphy.dart / .freezed.dart filter.
      File('${entities.path}/model.g.dart').writeAsStringSync(
        'import \'zorphy_annotation/zorphy_annotation.dart\';\n'
        '@ZorphyEntity\nclass GeneratedG {}\n',
      );
      File('${entities.path}/model.zorphy.dart').writeAsStringSync(
        'import \'zorphy_annotation/zorphy_annotation.dart\';\n'
        '@ZorphyEntity\nclass GeneratedZ {}\n',
      );
      File('${entities.path}/model.freezed.dart').writeAsStringSync(
        'import \'zorphy_annotation/zorphy_annotation.dart\';\n'
        '@ZorphyEntity\nclass GeneratedF {}\n',
      );
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('list_entities lists the source class and enum but skips generated files', () async {
      // L206/L207/L208: the skip chain (`|| endsWith .g.dart/.zorphy.dart/
      // .freezed.dart`) must OR, not AND — a generated file must not be listed.
      // L217: the enum must still be listed (its add is not removed).
      final response = await _callTool('list_entities', {
        'directory': entities.path,
      });
      final text = _text(response);
      expect(_isError(response), isFalse, reason: text);
      expect(text, contains('Model'), reason: text);
      expect(text, contains('Color'), reason: 'the enum must be listed: $text');
      expect(text, isNot(contains('GeneratedG')), reason: text);
      expect(text, isNot(contains('GeneratedZ')), reason: text);
      expect(text, isNot(contains('GeneratedF')), reason: text);
    });
  });

  group('runProcessCapturingOutput', () {
    test('kills a process that outlives the timeout and does not let it finish', () async {
      // L99: the `process.kill(sigkill)` in the timeout catch must run — a
      // child that would write a marker after the timeout must be killed before
      // it can, and the call must report "was killed".
      final marker = '/tmp/zorphy_mt_marker_${_tempSeq++}';
      await expectLater(
        server.runProcessCapturingOutput('python3', [
          '-c',
          'import time; time.sleep(3); open("$marker", "w").close()',
        ], timeout: const Duration(milliseconds: 400)),
        throwsA(
          isA<StateError>().having(
            (e) => e.toString(),
            'message',
            contains('was killed'),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(
        File(marker).existsSync(),
        isFalse,
        reason: 'the child must be killed before its post-timeout write',
      );
    });
  });

  group('build handler (real subprocess failure)', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_build_');
      server.workspaceRootOverride = workdir.path; // no pubspec
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('a failing build reports the real runner error, not a kill', () async {
      // L53: `_buildTimeout` must be positive — a negative timeout would kill
      // the child immediately and surface "was killed" instead of the runner's
      // own diagnostic. Clean runs the (failing) build to completion and reports
      // build_runner's real error.
      final response = await _callTool('build', {});
      final text = _text(response);
      expect(_isError(response), isTrue, reason: text);
      expect(text, contains('build_runner exited'), reason: text);
      expect(text, isNot(contains('was killed')), reason: text);
    });
  });

  group('build --clean runs clean then build (real subprocess)', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_buildclean_');
      // Fixture: build_runner available offline; build.yaml references a
      // nonexistent builder, so `clean` succeeds but `build` fails. The buggy
      // single `clean build` invocation runs clean only and would report
      // success without ever building.
      // Caret, not an exact pin: an exact pin that is absent from the offline
      // pub cache makes `pub get --offline` fail and the test fail on
      // unmodified code, which aborts the mutation sweep with exit 2 and no
      // report (zorphy#1674). Caret resolves to the repo's own build_runner.
      final pkg = Directory('${workdir.path}/pkg')..createSync();
      File('${pkg.path}/pubspec.yaml').writeAsStringSync('''
name: fixture_pkg
environment:
  sdk: ^3.0.0
dev_dependencies:
  build_runner: ^2.17.2
''');
      File('${pkg.path}/build.yaml').writeAsStringSync('''targets:
  \$default:
    builders:
      ghost:fake:
        import: package:ghost/pkg.dart
        builderFactory: ghostBuilder
''');
      Directory('${pkg.path}/lib').createSync();
      File('${pkg.path}/lib/seed.dart').writeAsStringSync('int seed = 1;\n');
      final get = await Process.run('dart', [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: pkg.path);
      expect(
        get.exitCode,
        0,
        reason: 'fixture pub get --offline: ${get.stderr}',
      );
      server.workspaceRootOverride = pkg.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('build clean:true runs clean then build and surfaces the build failure', () async {
      // Buggy: one `clean build` invocation -> clean only -> spurious success.
      // Fixed: clean, then build -> the build failure is surfaced.
      final response = await _callTool('build', {'clean': true});
      expect(
        _isError(response),
        isTrue,
        reason:
            'clean:true must run build and surface its failure, not '
            'report success from clean alone: ${_text(response)}',
      );
      expect(_text(response), isNot(contains('was killed')));
    });
  });

  group('validate handler (findings rendering)', () {
    late Directory workdir;
    late Directory pkg;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_val_');
      pkg = Directory('${workdir.path}/pkg')..createSync();
      File('${pkg.path}/pubspec.yaml')
          .writeAsStringSync('name: pkg\nenvironment:\n  sdk: ^3.0.0\n');
      Directory('${pkg.path}/lib').createSync();
      File('${pkg.path}/lib/lib.dart')
          .writeAsStringSync('int add(int a, int b) => a - b;\n');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('validate renders each finding with its file path', () async {
      // L156 (lines list not cleared), L160 (filePath branch not swapped — the
      // mutant drops the " (path)" suffix) and L161 (the finding line not
      // corrupted) all show up in a validate that has one finding with a path.
      final response = await _callTool('validate', {'directory': pkg.path});
      final text = _text(response);
      expect(_isError(response), isFalse, reason: text);
      expect(text, contains('problem(s)'), reason: text);
      expect(text, contains('No dependencies section'), reason: text);
      // The finding line must use the "- " bullet — L161's mutant renders "+ ".
      expect(text, contains('- [error]'), reason: text);
      // The finding must carry its file path in parentheses — L160's swapped
      // branch would omit it. Use the symlink-resolved path (the tool resolves
      // /private/var while the temp dir is /var/folders).
      final realPubspec = File('${pkg.path}/pubspec.yaml')
          .resolveSymbolicLinksSync();
      expect(text, contains('($realPubspec)'), reason: text);
    });
  });

  group('new_entity confinement', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_conf_');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('new_entity rejects an entity dir that is a symlink out of the workspace', () async {
      // L20: `_confineDerivedTargets` must confine the derived entity dir and
      // its file — an outputDir inside the workspace whose entity dir is a
      // symlink to outside must be rejected before anything is written outside.
      final outside = await Directory.systemTemp.createTemp('zorphy_mt_out_');
      Directory('${workdir.path}/out').createSync();
      Link('${workdir.path}/out/evil').createSync(outside.path);
      final response = await _callTool('new_entity', {
        'name': 'Evil',
        'archetype': 'entity',
        'outputDir': '${workdir.path}/out',
      });
      expect(_isError(response), isTrue, reason: _text(response));
      expect(
        Directory('${outside.path}/evil').existsSync(),
        isFalse,
        reason: 'nothing may be written through the escaping symlink',
      );
      await outside.delete(recursive: true);
    });
  });

  group('MCP tool parity (issue 1458)', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_parity_');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    /// A package with the zorphy deps the validator expects, plus the given
    /// lib/ contents, and an optional extra/ source dir.
    void pkg({String lib = '', String extra = ''}) {
      File('${workdir.path}/pubspec.yaml').writeAsStringSync('''
name: parity_pkg
dependencies:
  zorphy: any
  zorphy_annotation: any
''');
      Directory('${workdir.path}/lib').createSync();
      File('${workdir.path}/lib/lib.dart').writeAsStringSync(lib);
      if (extra.isNotEmpty) {
        Directory('${workdir.path}/extra').createSync();
        File('${workdir.path}/extra/extra.dart').writeAsStringSync(extra);
      }
    }

    test('build accepts clean and surfaces the full runner failure', () async {
      // clean:true is accepted as a flag (not an argument error) and the
      // runner's diagnostic is surfaced in full (the old code cut it to a
      // 5-line tail).
      pkg(lib: 'int add(int a, int b) => a + b;\n');
      final clean = await _callTool('build', {'clean': true});
      expect(_isError(clean), isTrue, reason: _text(clean));
      expect(_text(clean), isNot(contains('was killed')));
      expect(_text(clean), contains('build_runner exited'));
      final text = _text(await _callTool('build', {}));
      expect(text, contains('build_runner exited'), reason: text);
      // The response carries the runner's diagnostic, not a bare 5-line stub:
      // the failure text is the full drained output.
      expect(
        text.length,
        greaterThan(80),
        reason: 'build output must not be truncated to a 5-line stub: $text',
      );
    });

    test('validate honors sourceDirs and renders line/fix metadata', () async {
      // Two entities with no generated files: the validator flags each as a
      // stale/missing artifact with a line number and a fix suggestion.
      pkg(
        lib: '@ZorphyEntity()\nclass LibEntity {}\n',
        extra: '@ZorphyEntity()\nclass ExtraEntity {}\n',
      );
      // sourceDirs = ['lib'] only: the extra/ entity must NOT be reported.
      final libOnly = await _callTool('validate', {
        'directory': workdir.path,
        'sourceDirs': ['lib'],
      });
      expect(_isError(libOnly), isFalse, reason: _text(libOnly));
      expect(_text(libOnly), contains('LibEntity'), reason: _text(libOnly));
      expect(
        _text(libOnly),
        isNot(contains('ExtraEntity')),
        reason: 'sourceDirs must limit the scan to the listed dirs',
      );

      // sourceDirs = ['lib', 'extra']: both are scanned and every finding
      // carries its line number and a fix suggestion.
      final both = await _callTool('validate', {
        'directory': workdir.path,
        'sourceDirs': ['lib', 'extra'],
      });
      expect(_isError(both), isFalse, reason: _text(both));
      final text = _text(both);
      expect(text, contains('LibEntity'), reason: text);
      expect(
        text,
        contains('ExtraEntity'),
        reason: 'sourceDirs must scan extra',
      );
      expect(
        text.contains(':'),
        isTrue,
        reason: 'finding must carry a line: $text',
      );
      expect(
        text.contains('Fix:'),
        isTrue,
        reason: 'finding must carry a fix: $text',
      );
    });
  });

  group('validate confines sourceDirs to the workspace root (issue 1557)', () {
    late Directory root;
    late Directory work; // the workspace root and the `directory` argument
    late Directory
    outside; // escape target: a sibling of work, outside the root

    /// A minimal package in [dir] carrying one entity, so a scan that reaches
    /// [dir] reports it by name.
    void pkgWithEntity(Directory dir, String entityName) {
      File('${dir.path}/pubspec.yaml').writeAsStringSync('''
name: confine_pkg
dependencies:
  zorphy: any
  zorphy_annotation: any
''');
      Directory('${dir.path}/lib').createSync();
      File('${dir.path}/lib/${entityName.toLowerCase()}.dart')
          .writeAsStringSync('@ZorphyEntity()\nclass $entityName {}\n');
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('zorphy_mt_1557_');
      work = Directory('${root.path}/work')..createSync();
      outside = Directory('${root.path}/outside')..createSync();
      pkgWithEntity(work, 'InsideEntity');
      pkgWithEntity(outside, 'OutsideEntity');
      server.workspaceRootOverride = work.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await root.delete(recursive: true);
    });

    test('rejects an absolute sourceDirs outside the workspace and never scans it', () async {
      // Unfixed, ProjectValidator does p.join(projectDir, <abs>) which resets
      // to the absolute path and scans the outside tree. The fix confines each
      // effectiveSourceDirs entry before the scanner runs.
      final response = await _callTool('validate', {
        'directory': work.path,
        'sourceDirs': [outside.path],
      });
      expect(_isError(response), isTrue, reason: _text(response));
      expect(
        _text(response),
        contains('sourceDirs'),
        reason: 'the rejection must name the confined argument',
      );
      expect(
        _text(response),
        isNot(contains('OutsideEntity')),
        reason: 'the outside directory must not be scanned',
      );
    });

    test(
      'rejects a ../ traversal in sourceDirs that escapes the workspace',
      () async {
        final response = await _callTool('validate', {
          'directory': work.path,
          'sourceDirs': ['../outside'],
        });
        expect(_isError(response), isTrue, reason: _text(response));
        expect(
          _text(response),
          contains('sourceDirs'),
          reason: 'the rejection must name the confined argument',
        );
        expect(
          _text(response),
          isNot(contains('OutsideEntity')),
          reason: 'the traversal target must not be scanned',
        );
      },
    );

    test('rejects a sourceDirs symlink that escapes the workspace', () async {
      // Pass the symlink itself, not its resolved target (the adversarial input).
      Link('${work.path}/escape').createSync(outside.path);
      final response = await _callTool('validate', {
        'directory': work.path,
        'sourceDirs': ['escape'],
      });
      expect(_isError(response), isTrue, reason: _text(response));
      expect(
        _text(response),
        contains('sourceDirs'),
        reason: 'the rejection must name the confined argument',
      );
      expect(
        _text(response),
        isNot(contains('OutsideEntity')),
        reason: 'nothing outside the workspace may be scanned',
      );
    });

    test('still accepts valid workspace-relative sourceDirs (AC2)', () async {
      Directory('${work.path}/sub').createSync();
      File('${work.path}/sub/inner.dart')
          .writeAsStringSync('@ZorphyEntity()\nclass InnerEntity {}\n');
      final ok = await _callTool('validate', {
        'directory': work.path,
        'sourceDirs': ['lib', 'sub'],
      });
      expect(_isError(ok), isFalse, reason: _text(ok));
      expect(_text(ok), contains('InsideEntity'), reason: _text(ok));
      expect(_text(ok), contains('InnerEntity'), reason: _text(ok));

      // Negative control: a symlink INSIDE the workspace pointing INSIDE is
      // accepted by confinement — the fix must not over-block it.
      Link('${work.path}/innerlink').createSync('${work.path}/sub');
      final linked = await _callTool('validate', {
        'directory': work.path,
        'sourceDirs': ['innerlink'],
      });
      expect(_isError(linked), isFalse, reason: _text(linked));
    });

    test('resolves sourceDirs against the directory argument (pins the confinement join)', () async {
      // directory is a subdir of the workspace root, and confinement is
      // against the root via p.join(directory, dir). A sourceDir that escapes
      // the subdir but stays inside the root is therefore accepted, while one
      // that escapes the root is still rejected. Dropping the join would confine
      // against the root and falsely reject the first case.
      Directory('${work.path}/a').createSync();
      Directory('${work.path}/b').createSync();
      File('${work.path}/a/pubspec.yaml')
          .writeAsStringSync('name: a\nenvironment:\n  sdk: ^3.0.0\n');
      File('${work.path}/b/sibling.dart')
          .writeAsStringSync('@ZorphyEntity()\nclass SiblingEntity {}\n');
      final ok = await _callTool('validate', {
        'directory': '${work.path}/a',
        'sourceDirs': ['../b'], // work/a/../b = work/b, inside the root
      });
      expect(_isError(ok), isFalse, reason: _text(ok));
      expect(_text(ok), contains('SiblingEntity'), reason: _text(ok));

      final escaped = await _callTool('validate', {
        'directory': '${work.path}/a',
        'sourceDirs': ['../../outside'], // work/a/../../outside = root/outside
      });
      expect(_isError(escaped), isTrue, reason: _text(escaped));
      expect(
        _text(escaped),
        isNot(contains('OutsideEntity')),
        reason: 'the escaped directory must not be scanned',
      );
    });
  });

  group('create_entity_from_json sample mode prefixNested', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_json_');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    /// Generates the root entity for a sample with a nested `address` object
    /// and returns every generated file's contents. Root is `PersonSample`
    /// (from the filename); nested `address` is `PersonSampleAddress` when
    /// prefixNested is on and the bare `Address` when off.
    Future<String> generate(Map<String, Object?> extra) async {
      final sample = File('${workdir.path}/PersonSample.json')
        ..writeAsStringSync('{"name":"Ada","address":{"city":"London"}}');
      final outDir = Directory(
        '${workdir.path}/out_${DateTime.utc(2026, 1, 15, 12, 0, 0).microsecondsSinceEpoch}',
      )..createSync();
      final response = await _callTool('create_entity_from_json', {
        'path': sample.path,
        'outputDir': outDir.path,
        ...extra,
      });
      expect(_isError(response), isFalse, reason: _text(response));
      final files = outDir
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.readAsStringSync())
          .join('\n');
      expect(
        files,
        isNotEmpty,
        reason: 'no entity was generated; response: ${_text(response)}',
      );
      return files;
    }

    test('prefixNested false emits the bare nested class name', () async {
      final generated = await generate({'prefixNested': false});
      expect(generated, contains('class \$Address'), reason: generated);
      expect(generated, isNot(contains('PersonSampleAddress')));
    });

    test(
      'default (prefixNested omitted) prefixes the nested class name',
      () async {
        final generated = await generate(const <String, Object?>{});
        expect(
          generated,
          contains('class \$PersonSampleAddress'),
          reason: generated,
        );
      },
    );
  });
  group('create_entity_from_json input guards', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_json_');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('a missing JSON file is reported as not found', () async {
      final response = await _callTool('create_entity_from_json', {
        'path': '${workdir.path}/missing.json',
      });
      expect(_isError(response), isTrue, reason: _text(response));
      expect(_text(response), contains('JSON file not found'));
    });

    test('a JSON array is rejected as not an object', () async {
      final file = File('${workdir.path}/array.json')
        ..writeAsStringSync('[1, 2, 3]');
      final response = await _callTool('create_entity_from_json', {
        'path': file.path,
      });
      expect(_isError(response), isTrue, reason: _text(response));
      expect(_text(response), contains('Expected a JSON object'));
    });
  });

  group('list_entities default directory', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_default_');
      server.workspaceRootOverride = workdir.path;
      final entities = Directory('${workdir.path}/lib/src/domain/entities')
        ..createSync(recursive: true);
      File('${entities.path}/default_model.dart')
          .writeAsStringSync('@ZorphyEntity\nclass DefaultModel {}\n');
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('omitting directory scans lib/src/domain/entities', () async {
      final response = await _callTool('list_entities', {});
      expect(_isError(response), isFalse, reason: _text(response));
      expect(_text(response), contains('DefaultModel'));
    });
  });

  group('migrate_v3 failure', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mt_mig_');
      server.workspaceRootOverride = workdir.path;
      Directory('${workdir.path}/empty').createSync();
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('a non-zero migrate exit is reported as an error', () async {
      final response = await _callTool('migrate_v3', {
        'path': '${workdir.path}/empty',
      });
      expect(_isError(response), isTrue, reason: _text(response));
      expect(_text(response), contains('migrate_v3 exited 2'));
    });
  });
}

/// Drives one `tools/call` through the server's own `main` over scripted
/// stdin/stdout (isolate-local, so it does not race other suites).
Future<Map<String, Object?>> _callTool(
  String tool,
  Map<String, Object?> arguments,
) async {
  final stdin = _ScriptedStdin([
    '{"jsonrpc":"2.0","id":1,"method":"initialize"}',
    '{"jsonrpc":"2.0","method":"notifications/initialized"}',
    '{"jsonrpc":"2.0","id":2,"method":"tools/call",'
        '"params":{"name":"$tool","arguments":'
        '${jsonEncode(arguments)}}}',
  ]);
  final out = _CapturedStdout();
  final err = _CapturedStdout();
  await IOOverrides.runZoned(
    () => server.main(const <String>[]),
    stdin: () => stdin,
    stdout: () => out,
    stderr: () => err,
  );
  await out.close();
  await err.close();
  final lines = const LineSplitter()
      .convert(out.text)
      .where((l) => l.isNotEmpty)
      .toList();
  for (final line in lines.reversed) {
    final decoded = jsonDecode(line) as Map<String, Object?>;
    if (decoded['id'] == 2) return decoded;
  }
  fail(
    'no tools/call response for $tool; stdout: ${out.text} stderr: ${err.text}',
  );
}

bool _isError(Map<String, Object?> response) {
  final result = response['result'];
  return result is Map && result['isError'] == true;
}

String _text(Map<String, Object?> response) {
  final result = response['result'];
  if (result is Map) {
    final content = result['content'];
    if (content is List && content.isNotEmpty) {
      final first = content.first;
      if (first is Map && first['text'] is String) {
        return first['text'] as String;
      }
    }
  }
  if (response['error'] is Map) return 'error: ${response['error']}';
  return response.toString();
}

/// A [Stdin] over a fixed script of lines, installed through [IOOverrides].
class _ScriptedStdin extends Stream<List<int>> implements Stdin {
  _ScriptedStdin(Iterable<String> lines)
    : _source = Stream<List<int>>.multi((controller) {
        for (final line in lines) {
          controller.add(utf8.encode('$line\n'));
        }
        unawaited(controller.close());
      });

  final Stream<List<int>> _source;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _source.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  int readByteSync() => throw UnsupportedError('readByteSync');

  @override
  String? readLineSync({
    Encoding encoding = systemEncoding,
    bool retainNewlines = false,
  }) => throw UnsupportedError('readLineSync');

  @override
  bool get echoMode => true;

  @override
  set echoMode(bool echoMode) {}

  @override
  bool get echoNewlineMode => true;

  @override
  set echoNewlineMode(bool echoNewlineMode) {}

  @override
  bool get lineMode => true;

  @override
  set lineMode(bool lineMode) {}

  @override
  bool get hasTerminal => false;

  @override
  bool get supportsAnsiEscapes => false;
}

/// A [Stdout] that keeps what was written, installed through [IOOverrides].
class _CapturedStdout implements Stdout {
  final StringBuffer _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  Encoding encoding = utf8;

  @override
  String lineTerminator = '\n';

  @override
  bool get hasTerminal => false;

  @override
  int get terminalColumns => 80;

  @override
  int get terminalLines => 24;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  IOSink get nonBlocking => this;

  @override
  void add(List<int> data) => _buffer.write(utf8.decode(data));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> get done async {}

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _buffer.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _buffer.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);
}
