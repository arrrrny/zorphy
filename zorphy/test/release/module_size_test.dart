/// The <= 350 LOC module ceiling for the monoliths of #1026 and #1116.
///
/// Each issue decomposes > 600-LOC sources along AST-stage boundaries and
/// names the ceiling per resulting source file. A ceiling nobody checks is a
/// suggestion: this test reads the tree and fails the moment one of those
/// modules grows back into a monolith.
library;

import 'dart:io';

import 'package:test/test.dart';

/// Repo-relative root the test resolves paths against.
const String repoRoot = '..';

/// The largest module any of the nine may leave behind.
const int moduleCeiling = 350;

/// The nine monoliths' files: each library file plus every part it owns.
///
/// The `src/` directory of `zorphy_annotation` holds unrelated modules, so its
/// files are listed instead of globbed.
const List<String> namedModules = <String>[
  'zorphy/lib/src/emission/polymorphic_class_emitter.dart',
  'zorphy/lib/src/emission/boundary_codec_emitter.dart',
  'zorphy/lib/src/emission/polymorphic_patch_emitter.dart',
  'zorphy/lib/src/parser/hierarchy_resolver.dart',
  'zorphy/lib/src/emission/mock_fixture_emitter.dart',
  'zorphy/lib/src/migration/v3_codemod.dart',
  'zorphy/lib/src/emission/entity_descriptor_generator.dart',
  'zorphy/lib/src/cli/services/project_validator.dart',
  'zorphy_annotation/lib/src/patch.dart',
  'zorphy_annotation/lib/src/patch_values.dart',
  'zorphy_annotation/lib/src/list_patch_op.dart',
  'zorphy_annotation/lib/src/map_patch_op.dart',
  'zorphy_annotation/lib/src/list_patch_delta.dart',
  'zorphy_annotation/lib/src/map_patch_delta.dart',
  // #1116: the six remaining monoliths.
  'zorphy/lib/src/contract_test/contract_test_ast_emitter.dart',
  'zorphy/lib/src/emission/archetype_composer.dart',
  'zorphy/lib/src/emission/intent_emitter.dart',
  'zorphy/lib/src/parser/polymorphic_ir.dart',
  'zorphy/lib/src/mcp/zorphy_mcp_server.dart',
  'zorphy/lib/src/cli/entity_creator.dart',
];

/// The `_part` directory beside a library file, when it exists.
String partDir(String libraryPath) =>
    libraryPath.substring(0, libraryPath.lastIndexOf('.dart'));

/// Every module of the nine: the library file and its parts.
List<String> allModules() {
  final modules = <String>[];
  for (final path in namedModules) {
    final file = File('$repoRoot/$path');
    if (file.existsSync()) modules.add(path);
    final directory = Directory('$repoRoot/${partDir(path)}');
    if (directory.existsSync()) {
      final prefix = '$repoRoot/';
      modules.addAll(
        directory
            .listSync()
            .whereType<File>()
            .map((File f) => f.path.replaceAll(r'\', '/'))
            .where((String p) => p.endsWith('.dart'))
            .map(
              (String p) =>
                  p.startsWith(prefix) ? p.substring(prefix.length) : p,
            ),
      );
    }
  }
  return modules;
}

void main() {
  test('every module of the nine monoliths is <= $moduleCeiling LOC', () {
    final oversized = <String>[];
    for (final path in allModules()) {
      final lines = File('$repoRoot/$path').readAsLinesSync().length;
      if (lines > moduleCeiling) oversized.add('$path: $lines');
    }
    expect(
      oversized,
      isEmpty,
      reason:
          '#1026 decomposes the nine monoliths to <= $moduleCeiling LOC per '
          'file; these grew back:\n${oversized.join('\n')}',
    );
  });
}
