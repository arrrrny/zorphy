import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/validation_result.dart';

void main() {
  group('ValidationFinding.toString', () {
    test('error severity with file and line', () {
      final f = ValidationFinding(
        message: 'bad thing',
        severity: ValidationSeverity.error,
        filePath: '/a/b.dart',
        lineNumber: 7,
      );
      final s = f.toString();
      expect(s, contains('ERROR  '));
      expect(s, contains('/a/b.dart:7'));
      expect(s, contains('bad thing'));
      expect(s, isNot(contains('Fix:')));
    });

    test('warning severity with file but no line', () {
      final f = ValidationFinding(
        message: 'careful',
        severity: ValidationSeverity.warning,
        filePath: '/a/b.dart',
      );
      final s = f.toString();
      expect(s, contains('WARN   '));
      expect(s, contains('/a/b.dart  '));
      expect(s, isNot(contains(':')));
    });

    test('info severity with fix suggestion', () {
      final f = ValidationFinding(
        message: 'consider',
        severity: ValidationSeverity.info,
        fixSuggestion: 'do X',
      );
      final s = f.toString();
      expect(s, contains('INFO   '));
      expect(s, contains('Fix: do X'));
    });

    test('none severity', () {
      final f = ValidationFinding(
        message: 'all good',
        severity: ValidationSeverity.none,
      );
      expect(f.toString(), contains('OK     '));
    });

    test('no file path omits the location segment', () {
      final f = ValidationFinding(
        message: 'no loc',
        severity: ValidationSeverity.error,
      );
      expect(f.toString(), isNot(contains('/')));
    });
  });

  group('ValidationResult', () {
    final findings = [
      ValidationFinding(message: 'e', severity: ValidationSeverity.error),
      ValidationFinding(message: 'w', severity: ValidationSeverity.warning),
      ValidationFinding(message: 'w2', severity: ValidationSeverity.warning),
      ValidationFinding(message: 'i', severity: ValidationSeverity.info),
      ValidationFinding(message: 'n', severity: ValidationSeverity.none),
    ];

    test('counts by severity', () {
      final r = ValidationResult(
        findings: findings,
        validatedDir: '/proj',
        filesScanned: 3,
      );
      expect(r.errorCount, 1);
      expect(r.warningCount, 2);
      expect(r.infoCount, 1);
    });

    test('hasErrors reflects error presence', () {
      final withErrors = ValidationResult(
        findings: findings,
        validatedDir: '/proj',
      );
      expect(withErrors.hasErrors, isTrue);
      final noErrors = ValidationResult(
        findings: [
          ValidationFinding(message: 'w', severity: ValidationSeverity.warning),
        ],
        validatedDir: '/proj',
      );
      expect(noErrors.hasErrors, isFalse);
    });

    test('hasIssues reflects non-empty findings', () {
      final empty = ValidationResult(findings: [], validatedDir: '/proj');
      expect(empty.hasIssues, isFalse);
      final nonEmpty = ValidationResult(
        findings: findings,
        validatedDir: '/proj',
      );
      expect(nonEmpty.hasIssues, isTrue);
    });

    test('toString empty findings reports no issues', () {
      final r = ValidationResult(findings: [], validatedDir: '/proj');
      final s = r.toString();
      expect(s, contains('Zorphy Validation Report'));
      expect(s, contains('Directory: /proj'));
      expect(s, contains('Files scanned: 0'));
      expect(s, contains('No issues found.'));
      expect(s, isNot(contains('Summary:')));
    });

    test('toString with findings prints each and a summary', () {
      final r = ValidationResult(
        findings: findings,
        validatedDir: '/proj',
        filesScanned: 5,
      );
      final s = r.toString();
      expect(s, contains('Summary: 1 error(s), 2 warning(s), 1 info'));
      expect(s, contains('e'));
      expect(s, contains('w'));
      // The blank separator line precedes the summary block.
      expect(s, contains('\n\nSummary: 1 error(s)'));
    });

    test('default filesScanned is zero', () {
      final r = ValidationResult(findings: [], validatedDir: '/proj');
      expect(r.filesScanned, 0);
    });
  });
}
