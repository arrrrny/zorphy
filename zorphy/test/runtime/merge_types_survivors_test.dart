import 'package:test/test.dart';
import 'package:zorphy/src/merge/merge_types.dart';

// Feature 824 (specs/824-mutation-ratchet-survivors): pins the surviving mutant of
// lib/src/merge/merge_types.dart.
//
// L57 `'Conflict at line ${line + 1}: $message\n'` -> `${line - 1}`:
// `line` is 0-based internally while the message is read by a human, so the
// 1-based rendering is the contract. Both tests assert the rendered number,
// not merely that a message exists: line 4 must read 5 (the mutant reads 3)
// and line 0 must read 1 (the mutant reads -1).

void main() {
  group('MergeConflict.toString (L57)', () {
    test('renders the 1-based line number', () {
      const conflict = MergeConflict(
        message: 'Generated block at line 4 has no matching generated content',
        line: 4,
        existingContent: 'class A {}',
        generatedContent: 'class B {}',
        suggestion: 'Align the generated markers',
      );
      expect(
        conflict.toString(),
        'Conflict at line 5: '
        'Generated block at line 4 has no matching generated content\n'
        '  Suggestion: Align the generated markers',
      );
    });

    test('the first line renders as line 1, never line -1', () {
      const conflict = MergeConflict(
        message: 'overlapping generated region',
        line: 0,
        existingContent: '',
        generatedContent: '',
        suggestion: 'Move the marker',
      );
      expect(
        conflict.toString(),
        startsWith('Conflict at line 1: overlapping generated region'),
      );
    });
  });
}
