// The parity gate: every tool the server advertises is proven by a test, and
// the deliberately excluded commands stay out (FR-002, FR-007, C-001/C-005).
//
// Without this, a new tool can ship with no test and nothing notices — which is
// exactly how `create_enum` and `list_entities` stayed uncovered.

import 'dart:io';

import 'package:test/test.dart';

import '../support/mcp_harness.dart';

/// The CLI commands that are deliberately NOT exposed over MCP, with the reason.
const excluded = <String, String>{
  'watch': 'blocking file-watch loop — never returns a result',
  'self-update': 'replaces the running binary mid-session',
};

void main() {
  test('every advertised tool is referenced by a test in test/cli', () async {
    final root = await scratchProject();
    final tools = await advertisedTools(root);
    expect(tools, isNotEmpty);

    final sources = Directory('test/cli')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('_test.dart'))
        .map((file) => file.readAsStringSync())
        .join('\n');

    final untested = tools
        .where((tool) => !sources.contains("'$tool'"))
        .toList();
    expect(
      untested,
      isEmpty,
      reason: 'advertised tools with no test: $untested',
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('the excluded commands are absent from the catalog', () async {
    final root = await scratchProject();
    final tools = await advertisedTools(root);

    for (final command in excluded.keys) {
      expect(
        tools,
        isNot(contains(command)),
        reason: '$command is excluded: ${excluded[command]}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('the catalog documents why they are excluded', () {
    final source = File('lib/src/mcp/zorphy_mcp_server.dart')
        .readAsStringSync();
    for (final reason in excluded.values) {
      expect(
        source.toLowerCase(),
        contains(reason.split(' — ').first.toLowerCase()),
        reason: 'the exclusion reason must be recorded in the server source',
      );
    }
  });
}
