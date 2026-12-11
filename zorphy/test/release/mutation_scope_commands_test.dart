import 'dart:io';

import 'package:test/test.dart';

/// The manifest's commands are the suite a mutant is judged by, so a scope entry
/// whose own tests never run is graded by tests that never call it.
///
/// The `zorphy` manifest reaches the annotation tree through
/// `../zorphy_annotation/` entries, and every rung before this change ran
/// `dart test` inside the `zorphy` package. `lib/src/zorphy_entity_descriptor.dart`
/// paid for that: two of its sixteen mutants survived the whole runtime suite
/// while the annotation package's own `zorphy_entity_descriptor_test.dart` — 200
/// tests that exercise the extension directly — was never executed.
///
/// The property pinned here is deliberately narrow: while a `../zorphy_annotation/`
/// entry exists, one of the manifest's commands must run the annotation suite.
/// It says nothing about the rest of the ladder, so rungs can be added or
/// reordered without rewriting this test.
void main() {
  final manifest = File('mutation-scope.xml');
  final annotationSuite = File(
    '${Directory.current.parent.path}/scripts/mutation_annotation_suite.sh',
  );

  List<String> files(String source) =>
      RegExp(r'<file>(.*?)</file>')
          .allMatches(source)
          .map((match) => match.group(1)!.trim())
          .toList();

  List<String> commands(String source) => RegExp(
    r'<command\b[^>]*>(.*?)</command>',
    dotAll: true,
  ).allMatches(source).map((match) => match.group(1)!.trim()).toList();

  test('an annotation entry is graded by the annotation suite', () {
    final source = manifest.readAsStringSync();
    final annotationEntries = files(source)
        .where((path) => path.startsWith('../zorphy_annotation/'))
        .toList();

    expect(
      annotationEntries,
      isNotEmpty,
      reason:
          'this test exists because the manifest reaches the annotation tree; '
          'if that stops being true, delete the test with the entries',
    );

    final runners = commands(source)
        .where((command) => command.contains('mutation_annotation_suite.sh'));
    expect(
      runners,
      isNotEmpty,
      reason:
          'the manifest names ${annotationEntries.length} annotation file(s) '
          '(${annotationEntries.join(', ')}) and no command runs their own '
          'suite, so every mutant there is graded by `zorphy` tests that may '
          'never call the code. Add `bash ../scripts/mutation_annotation_suite.sh` '
          'as a ladder rung; it costs a survivor only, because mutation_test '
          'stops at the first command that detects a mutant.',
    );
  });

  test('the annotation suite script runs the annotation package', () {
    expect(
      annotationSuite.existsSync(),
      isTrue,
      reason: 'the manifest names ${annotationSuite.path}',
    );
    final source = annotationSuite.readAsStringSync();
    expect(
      source,
      contains('zorphy_annotation'),
      reason: 'the rung must chdir into the package whose files it grades',
    );
    expect(
      source,
      contains('dart test'),
      reason: 'a rung that runs no tests kills nothing',
    );
  });
}
