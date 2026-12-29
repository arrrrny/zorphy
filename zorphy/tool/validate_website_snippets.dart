// Validates the ```dart code fences in the zorphy website guides against the
// real generator: every fence page is concatenated (in document order, since a
// page's fences form one coherent example) and analyzed in a harness package
// that path-depends on zorphy + zorphy_annotation. A fence using the documented
// v3 API that does not compile is a docs bug.
//
// Usage:
//   dart run tool/validate_website_snippets.dart --website <websiteDir>
//
// The harness resolves hosted zorphy / zorphy_annotation ^3.11.8 (the
// documented version); there are no path-override flags.
//
// Pages whose fences import a package the harness does not provide (e.g. an
// illustrative cross-library `package:app/...`) are reported as EXTERNAL and
// excluded from the pass/fail set, with the reason printed.
import 'dart:io';

const _preamble = '''
import 'package:zorphy/zorphy.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';
''';

Future<void> main(List<String> args) async {
  final website = _arg(args, '--website') ?? 'website/src/content/docs';

  final docsDir = Directory(website);
  if (!docsDir.existsSync()) {
    stderr.writeln('website docs dir not found: $website');
    exit(2);
  }

  final pages = <String>[];
  await for (final e in docsDir.list(recursive: true)) {
    if (e is File && e.path.endsWith('.md')) pages.add(e.path);
  }
  pages.sort();

  final harness = Directory.systemTemp.createTempSync('zorphy_snippets_');
  final lib = Directory('${harness.path}/lib')..createSync();
  File('${harness.path}/pubspec.yaml').writeAsStringSync('''
name: snippet_harness
description: website fence compile harness
environment:
  sdk: ^3.13.0
dependencies:
  zorphy: ^3.11.8
  zorphy_annotation: ^3.11.8
''');

  // Resolve the harness path deps so `dart analyze` sees them.
  final pubGet = await Process.run('dart', [
    'pub',
    'get',
  ], workingDirectory: harness.path);
  if (pubGet.exitCode != 0) {
    stderr.writeln(
      'harness pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}',
    );
    exit(2);
  }

  final results = <String>[]; // page\tSTATUS\tnote
  var failures = 0;
  var external = 0;

  for (final page in pages) {
    final text = File(page).readAsStringSync();
    final fences = _extractDartFences(text);
    if (fences.isEmpty) continue;
    final body = '$_preamble\n${fences.join('\n\n')}';
    final slug = '${page.replaceAll('/', '_').replaceAll('.md', '')}.dart';
    File('${lib.path}/$slug').writeAsStringSync(body);

    // Detect an external package import the harness does not provide.
    if (RegExp(r"package:(?!zorphy|zorphy_annotation)\w+").hasMatch(body)) {
      results.add(
        '$page\tEXTERNAL\t(imports a package the harness does not provide)',
      );
      external++;
      continue;
    }
  }

  // Analyze the whole harness in one go.
  final analyze = await Process.run('dart', [
    'analyze',
    '--format',
    'machine',
    lib.path,
  ]);
  final out = '${analyze.stdout}\n${analyze.stderr}';
  // `dart analyze --format machine` emits pipe-separated records:
  //   SEVERITY|CODE|TYPE|FILE|LINE|COLUMN|LENGTH|MESSAGE
  // The old colon-separated file:line:col: SEVERITY regex never matched this
  // flag, so errorFiles stayed empty and every page reported OK (false green).
  final errorFiles = <String>{};
  for (final line in out.split('\n')) {
    final f = line.split('|');
    if (f.length >= 8 && f[0] == 'ERROR') errorFiles.add(f[3]);
  }

  for (final page in pages) {
    final slug = '${page.replaceAll('/', '_').replaceAll('.md', '')}.dart';
    if (results.any((r) => r.startsWith('$page\tEXTERNAL'))) continue;
    if (errorFiles.any((f) => f.endsWith(slug))) {
      results.add('$page\tFAIL\t(analyze errors)');
      failures++;
    } else {
      results.add('$page\tOK\t');
    }
  }

  for (final r in results) {
    final parts = r.split('\t');
    stderr.writeln(
      '${parts[1].padRight(8)} ${parts[0]} ${parts.length > 2 ? parts[2] : ''}',
    );
  }
  stdout.writeln(
    'pages: ${results.length}  ok: ${results.where((r) => r.endsWith('\tOK\t')).length}  '
    'fail: $failures  external: $external',
  );
  exit(failures == 0 ? 0 : 1);
}

String? _arg(List<String> args, String flag) {
  final i = args.indexOf(flag);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}

/// Extracts the bodies of all ```dart / ```Dart fences, in order.
List<String> _extractDartFences(String text) {
  final re = RegExp(r'```[dD]art\n(.*?)\n```', dotAll: true);
  return re.allMatches(text).map((m) => m.group(1)!).toList();
}
