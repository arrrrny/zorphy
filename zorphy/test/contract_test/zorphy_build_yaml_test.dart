import 'dart:io';

import 'package:test/test.dart';

/// The `zorphy_contract_test` builder's build-phase ordering.
///
/// The builder consumes the `.zorphy.dart` part `zorphy:zorphy` writes, but
/// `applies_builders` alone does not enforce build-phase ordering: on a clean
/// build the contract builder can run before the part exists and a field typed
/// with a part-declared class degrades to `object`. The fix is
/// `required_inputs: [".zorphy.dart"]` on the builder. This test fails when the
/// declaration is missing, so the ordering fix cannot regress silently.
void main() {
  test('zorphy_contract_test declares required_inputs: [".zorphy.dart"]', () {
    final yaml = File('build.yaml').readAsStringSync();
    final section = _builderSection(yaml, 'zorphy_contract_test');
    expect(
      section,
      contains('required_inputs'),
      reason: 'the contract builder must wait for the zorphy part',
    );
    expect(section, contains('.zorphy.dart'));
  });
}

/// The body of the named builder under `builders:`, until the next top-level
/// builder key (a line with no leading spaces) or end of file.
String _builderSection(String yaml, String name) {
  final lines = yaml.split('\n');
  final start = lines.indexWhere((l) => l == '  $name:');
  expect(start, greaterThanOrEqualTo(0), reason: 'builder $name not found');
  final buffer = <String>[];
  for (var i = start + 1; i < lines.length; i++) {
    final line = lines[i];
    if (line.isNotEmpty && !line.startsWith(' ') && !line.startsWith('\t')) {
      break; // next top-level key
    }
    buffer.add(line);
  }
  return buffer.join('\n');
}
