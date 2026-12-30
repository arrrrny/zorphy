// Parity (#1457): the CLI `from-json`, the library `JsonToEntity`, and the MCP
// `create_entity_from_json` (sample mode) must infer identical entity fields
// from the same JSON sample — one shared engine, three paths.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/json_to_entity.dart';
import 'package:zorphy/src/cli/commands/entity_commands.dart';

import '../support/mcp_harness.dart';

/// Extracts `(fieldName, baseType, nullable)` from every `<type> get <name>;`
/// getter in an entity source.
Set<(String, String, bool)> _getters(String source) {
  final fields = <(String, String, bool)>{};
  final getter = RegExp(
    r'^\s*([\w<>?,$.]+?)\s+get\s+(\w+);\s*$',
    multiLine: true,
  );
  for (final match in getter.allMatches(source)) {
    final rawType = match.group(1)!.trim();
    final nullable = rawType.endsWith('?');
    final baseType = nullable
        ? rawType.substring(0, rawType.length - 1)
        : rawType;
    fields.add((match.group(2)!, baseType, nullable));
  }
  return fields;
}

/// Drops the synthetic principal-key `id` the entity creator injects when the
/// sample has no `id` — a generation concern, not an inference result, so it
/// must not participate in the parity comparison.
Set<(String, String, bool)> _withoutSyntheticId(
  Set<(String, String, bool)> fields,
  Map<String, dynamic> sample,
) {
  if (sample.containsKey('id')) return fields;
  return fields.where((f) => f.$1 != 'id').toSet();
}

void main() {
  const sample = <String, dynamic>{
    'name': 'Ada',
    'age': 36,
    'score': 1.5,
    'active': true,
    'tags': ['x', 'y'],
    'address': {'city': 'Izmir'},
    'note': null,
  };

  test('CLI, library and MCP infer identical fields from one sample', () async {
    final root = await Directory.systemTemp.createTemp('zorphy_parity_');
    addTearDown(() => root.delete(recursive: true));

    // CLI leg: `zorphy from-json` into a scratch output dir.
    final cliFile = File('${root.path}/cli_input.json')
      ..writeAsStringSync(jsonEncode(sample));
    final cliOut = Directory('${root.path}/cli_out');
    await cliOut.create(recursive: true);
    final cliErr = StringBuffer();
    final cliCode =
        await (CommandRunner<int>(
          'zorphy_cli',
          '',
        )..addCommand(FromJsonCommand(errorOutput: cliErr))).run([
          'from-json',
          cliFile.path,
          '--name',
          'Parity',
          '--output',
          cliOut.path,
        ]);
    expect(cliCode, 0, reason: cliErr.toString());
    final cliFields = _withoutSyntheticId(
      _getters(File('${cliOut.path}/parity/parity.dart').readAsStringSync()),
      sample,
    );

    // Library leg: JsonToEntity over the same sample (same root name).
    final libFields = <(String, String, bool)>{
      for (final f in JsonToEntity().parse(sample, 'Parity').fields)
        (
          f.name,
          f.type.endsWith('?')
              ? f.type.substring(0, f.type.length - 1)
              : f.type,
          f.nullable,
        ),
    };

    // MCP leg: create_entity_from_json (sample mode) in a scratch project.
    final mcpRoot = await scratchProject();
    final mcpSample = File('${mcpRoot.path}/Parity.json')
      ..writeAsStringSync(jsonEncode(sample));
    final response = await callTool(
      mcpRoot,
      'create_entity_from_json',
      arguments: {'path': mcpSample.path},
    );
    expect(response['error'], isNull, reason: resultText(response));
    final pathMatch = RegExp(r'Path:\s*(.+)').firstMatch(resultText(response));
    expect(pathMatch, isNotNull, reason: resultText(response));
    final mcpPath = pathMatch!.group(1)!.trim();
    final mcpSource = File(
      mcpPath.startsWith('/') ? mcpPath : '${mcpRoot.path}/$mcpPath',
    ).readAsStringSync();
    final mcpFields = _withoutSyntheticId(_getters(mcpSource), sample);

    // All three paths must agree on the inferred field set.
    expect(cliFields, isNotEmpty);
    expect(mcpFields, isNotEmpty);
    expect(cliFields, libFields, reason: 'CLI vs library');
    expect(mcpFields, libFields, reason: 'MCP vs library');
    expect(cliFields, mcpFields, reason: 'CLI vs MCP');
  });
}
