// Paired test for zorphy/lib/src/cli/models/validation_result.dart (§3.9).
// ValidationSeverity / ValidationFinding / ValidationResult: the finding
// rendering (severity prefix, file:line, fix suggestion) and the aggregated
// counts / hasErrors / hasIssues / summary. The counting and rendering
// branches are the behavior.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/validation_result.dart';

void main() {
  group('ValidationFinding.toString', () {
    test('prefixes the severity and includes file:line and the fix', () {
      final finding = ValidationFinding(
        message: 'bad key',
        severity: ValidationSeverity.error,
        filePath: 'lib/a.dart',
        lineNumber: 10,
        fixSuggestion: 'rename it',
      );
      final out = finding.toString();
      expect(out, contains('ERROR'));
      expect(out, contains('lib/a.dart:10'));
      expect(out, contains('bad key'));
      expect(out, contains('Fix: rename it'));
    });

    test('uses the WARN prefix for warnings and OK for none', () {
      final warning = ValidationFinding(
        message: 'meh',
        severity: ValidationSeverity.warning,
      );
      expect(warning.toString(), contains('WARN'));
      expect(warning.toString(), isNot(contains('Fix:')));

      final none = ValidationFinding(
        message: 'fine',
        severity: ValidationSeverity.none,
      );
      expect(none.toString(), contains('OK'));
    });
  });

  group('ValidationResult counts and summary', () {
    test('counts severities and flags errors/issues', () {
      final result = ValidationResult(
        findings: [
          ValidationFinding(message: 'e', severity: ValidationSeverity.error),
          ValidationFinding(message: 'w', severity: ValidationSeverity.warning),
          ValidationFinding(message: 'i', severity: ValidationSeverity.info),
          ValidationFinding(message: 'e2', severity: ValidationSeverity.error),
        ],
        validatedDir: '/proj',
        filesScanned: 3,
      );
      expect(result.errorCount, 2);
      expect(result.warningCount, 1);
      expect(result.infoCount, 1);
      expect(result.hasErrors, isTrue);
      expect(result.hasIssues, isTrue);
      expect(
        result.toString(),
        contains('Summary: 2 error(s), 1 warning(s), 1 info'),
      );
    });

    test('no findings means no issues and a clean report', () {
      final result = ValidationResult(
        findings: const [],
        validatedDir: '/proj',
      );
      expect(result.hasErrors, isFalse);
      expect(result.hasIssues, isFalse);
      expect(result.toString(), contains('No issues found.'));
    });
  });
}
