// Paired test for lib/src/parser/declared_type_text.dart: the declared type
// text a fragment's source wrote, recovered from source only when the
// analyzer's display string cannot name the type from that library.
//
// The runtime recovery shapes (field/getter/parameter, nested invalid
// arguments, mixins, extensions, enums) are asserted in
// test/runtime/declared_type_text_evaluated_test.dart. This pair owns the
// visibility rule: a type imported only under a prefix keeps that prefix,
// because the generated part resolves names against the declaration
// library's imports (arrrrny/zorphy#1287 review).

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/declared_type_text.dart';

Future<void> _withLibrary(
  Map<String, String> sources,
  Future<void> Function(LibraryElement library) body, {
  String entry = 'types.dart',
}) async {
  final root = Directory('test/.declared_type_text_pair_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  try {
    for (final source in sources.entries) {
      File('${fixture.path}/${source.key}').writeAsStringSync(source.value);
    }
    final path = '${fixture.path}/$entry';
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    try {
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      await body(resolved.element);
    } finally {
      await collection.dispose();
    }
  } finally {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  }
}

void main() {
  test('a prefix-only type keeps its written spelling', () async {
    await _withLibrary(
      {
        'contract.dart': 'class CommandData {}\n',
        'types.dart':
            "import 'contract.dart' as p;\n"
            'class Holder {\n'
            '  p.CommandData? direct;\n'
            '  List<p.CommandData> many = const [];\n'
            '}\n',
      },
      (library) async {
        final holder = library.classes.singleWhere((c) => c.name == 'Holder');
        final direct = holder.fields
            .singleWhere((f) => f.name == 'direct')
            .firstFragment;
        final many = holder.fields
            .singleWhere((f) => f.name == 'many')
            .firstFragment;

        expect(declaredTypeText(direct.element.type, direct), 'p.CommandData?');
        expect(
          declaredTypeText(many.element.type, many),
          'List<p.CommandData>',
        );
      },
    );
  });

  test('an unprefixed type keeps the analyzer display string', () async {
    await _withLibrary(
      {
        'contract.dart': 'class CommandData {}\n',
        'types.dart':
            "import 'contract.dart';\n"
            'class Holder {\n'
            '  CommandData? direct;\n'
            '}\n',
      },
      (library) async {
        final holder = library.classes.singleWhere((c) => c.name == 'Holder');
        final direct = holder.fields
            .singleWhere((f) => f.name == 'direct')
            .firstFragment;

        expect(declaredTypeText(direct.element.type, direct), 'CommandData?');
      },
    );
  });

  test('a hidden name recovers the prefix spelling from source', () async {
    await _withLibrary(
      {
        'contract.dart': 'class CommandData {}\n',
        'types.dart':
            "import 'contract.dart' hide CommandData;\n"
            "import 'contract.dart' as p;\n"
            'class Holder {\n'
            '  p.CommandData direct = p.CommandData();\n'
            '}\n',
      },
      (library) async {
        final holder = library.classes.singleWhere((c) => c.name == 'Holder');
        final direct = holder.fields
            .singleWhere((f) => f.name == 'direct')
            .firstFragment;

        expect(declaredTypeText(direct.element.type, direct), 'p.CommandData');
      },
    );
  });

  test('a Record or Function field containing a prefixed type recovers the '
      'source spelling', () async {
    // Regression for issue #1440: `_isVisibleUnprefixed` / `_containsInvalidType`
    // recursed only into `InterfaceType`, so a Record/Function field whose
    // argument is only visible under a prefix was reported visible and returned
    // the prefix-dropping display string (`({CommandData a, int b})`), which
    // does not compile in the declaring library. The recursion into
    // `RecordType`/`FunctionType` must fall back to the source spelling.
    await _withLibrary(
      {
        'contract.dart': 'class CommandData {}\n',
        'types.dart':
            "import 'contract.dart' as p;\n"
            'class Holder {\n'
            '  ({p.CommandData a, int b}) record;\n'
            '  void Function(p.CommandData cb) callback;\n'
            '}\n',
      },
      (library) async {
        final holder = library.classes.singleWhere((c) => c.name == 'Holder');
        final record = holder.fields
            .singleWhere((f) => f.name == 'record')
            .firstFragment;
        final callback = holder.fields
            .singleWhere((f) => f.name == 'callback')
            .firstFragment;

        expect(
          declaredTypeText(record.element.type, record),
          '({p.CommandData a, int b})',
        );
        expect(
          declaredTypeText(callback.element.type, callback),
          'void Function(p.CommandData cb)',
        );
      },
    );
  });

  test(
    'parseString runs at most once per fragment across N recovery fields',
    () async {
      await _withLibrary(
        {
          'contract.dart': 'class CommandData {}\n',
          'types.dart':
              "import 'contract.dart' as p;\n"
              'class Holder {\n'
              '  p.CommandData? a;\n'
              '  p.CommandData? b;\n'
              '  p.CommandData? c;\n'
              '  p.CommandData? d;\n'
              '  p.CommandData? e;\n'
              '}\n',
        },
        (library) async {
          final holder = library.classes.singleWhere((c) => c.name == 'Holder');
          var parses = 0;
          countingParse(String content, String path) {
            parses++;
            return parseString(
              content: content,
              path: path,
              throwIfDiagnostics: false,
            ).unit;
          }

          // Every field needs recovery (imported only under `p`, so the display
          // string is not unprefixed-visible) — all five share one fragment.
          for (final f in holder.fields) {
            expect(
              declaredTypeText(f.type, f.firstFragment, parse: countingParse),
              'p.CommandData?',
            );
          }
          expect(
            parses,
            1,
            reason:
                'parseString should run once per fragment, not once per field '
                '(issue #1593)',
          );
        },
      );
    },
  );

  test('parseString runs once per library fragment (no cross-library cache '
      'hit)', () async {
    int aParses = 0;
    await _withLibrary(
      {
        'contract.dart': 'class CommandData {}\n',
        'types.dart':
            "import 'contract.dart' as p;\n"
            'class Holder {\n'
            '  p.CommandData? a;\n'
            '  p.CommandData? b;\n'
            '}\n',
      },
      (library) async {
        final holder = library.classes.singleWhere((c) => c.name == 'Holder');
        countingParse(String content, String path) {
          aParses++;
          return parseString(
            content: content,
            path: path,
            throwIfDiagnostics: false,
          ).unit;
        }

        for (final f in holder.fields) {
          expect(
            declaredTypeText(f.type, f.firstFragment, parse: countingParse),
            'p.CommandData?',
          );
        }
        expect(aParses, 1, reason: 'one parse per library fragment (A)');
      },
    );
    int bParses = 0;
    await _withLibrary(
      {
        'other.dart': 'class Other {}\n',
        'types.dart':
            "import 'other.dart' as o;\n"
            'class Holder {\n'
            '  o.Other? a;\n'
            '  o.Other? b;\n'
            '}\n',
      },
      (library) async {
        final holder = library.classes.singleWhere((c) => c.name == 'Holder');
        countingParse(String content, String path) {
          bParses++;
          return parseString(
            content: content,
            path: path,
            throwIfDiagnostics: false,
          ).unit;
        }

        for (final f in holder.fields) {
          expect(
            declaredTypeText(f.type, f.firstFragment, parse: countingParse),
            'o.Other?',
          );
        }
        expect(bParses, 1, reason: 'one parse per library fragment (B)');
      },
    );
  });

  test('the parser source carries no experimental_member_use suppression', () {
    // Issue #1583 criterion 2: the analyzer APIs this parser uses are stable in
    // the locked analyzer (14.8.0), so the file-level
    // `// ignore_for_file: experimental_member_use` header is dead. The A+
    // lint baseline keeps `experimental_member_use` enabled, so re-adding the
    // suppression would hide a real diagnostic. The pattern matches the
    // directive anywhere on a line — a trailing `// ignore:` on a code line
    // is a suppression too (review #1721).
    final source = File('lib/src/parser/declared_type_text.dart')
        .readAsStringSync();
    final guard = RegExp(
      r'//\s*ignore(_for_file)?:.*experimental_member_use',
      multiLine: true,
    );
    expect(
      guard.hasMatch(source),
      isFalse,
      reason:
          'declared_type_text.dart must not suppress '
          'experimental_member_use (issue #1583)',
    );
    // A suppression trailing a code line is the form the line-start anchor
    // misses: it must be caught too (review of PR #1721).
    expect(
      guard.hasMatch(
        'final display = type.getDisplayString(); '
        '// ignore: experimental_member_use\n',
      ),
      isTrue,
      reason:
          'the guard must catch a trailing experimental_member_use '
          'suppression (review #1721)',
    );
  });
}
