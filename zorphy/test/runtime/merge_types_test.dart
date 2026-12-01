// Row 45 (specs/440): pin the 1-based line rendering of MergeConflict.
//
// merge_types.dart generates exactly ONE mutant for the whole file —
// `line + 1` → `line - 1` in `MergeConflict.toString()` (p34 dry-count,
// Line57_builtin.arith.add_0) — because no suite rendered the conflict
// message at all.

import 'package:test/test.dart';
import 'package:zorphy/src/merge/merge_types.dart';

void main() {
  group('MergeConflict.toString', () {
    test('renders the stored 0-based line as 1-based with the suggestion', () {
      const conflict = MergeConflict(
        message: 'duplicate field',
        line: 3,
        existingContent: 'final int a = 0;',
        generatedContent: 'final int a = 1;',
        suggestion: 'rename the generated field',
      );
      expect(
        conflict.toString(),
        'Conflict at line 4: duplicate field\n'
        '  Suggestion: rename the generated field',
      );
    });

    test('line 0 renders as line 1', () {
      const conflict = MergeConflict(
        message: 'header clash',
        line: 0,
        existingContent: '',
        generatedContent: '',
        suggestion: 'keep existing',
      );
      expect(conflict.toString(), startsWith('Conflict at line 1:'));
    });
  });
}
