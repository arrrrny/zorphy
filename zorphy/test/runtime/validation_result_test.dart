// Mutation-coverage suite for the CLI validation result model (specs/440
// row 62): exact-string toString pins for every severity arm plus the
// aggregated count/report rendering.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/validation_result.dart';

void main() {
  group('ValidationFinding.toString', () {
    test('error with path, line and fix', () {
      const f = ValidationFinding(
        message: 'bad',
        severity: ValidationSeverity.error,
        filePath: '/a/b.dart',
        lineNumber: 42,
        fixSuggestion: 'do_x',
      );
      expect(f.toString(), 'ERROR  /a/b.dart:42  bad\n       Fix: do_x\n');
    });

    test('warning with path but no line', () {
      const f = ValidationFinding(
        message: 'meh',
        severity: ValidationSeverity.warning,
        filePath: '/a/b.dart',
      );
      expect(f.toString(), 'WARN   /a/b.dart  meh\n');
    });

    test('info without path', () {
      const f = ValidationFinding(
        message: 'note',
        severity: ValidationSeverity.info,
      );
      expect(f.toString(), 'INFO   note\n');
    });

    test('none severity renders OK prefix', () {
      const f = ValidationFinding(
        message: 'fine',
        severity: ValidationSeverity.none,
      );
      expect(f.toString(), 'OK     fine\n');
    });

    test('zero line number still renders', () {
      const f = ValidationFinding(
        message: 'm',
        severity: ValidationSeverity.error,
        filePath: '/z.dart',
        lineNumber: 0,
      );
      expect(f.toString(), 'ERROR  /z.dart:0  m\n');
    });

    test('absent fix prints no Fix line', () {
      const f = ValidationFinding(
        message: 'm',
        severity: ValidationSeverity.warning,
        filePath: '/z.dart',
        lineNumber: 7,
      );
      expect(f.toString(), isNot(contains('Fix:')));
    });
  });

  group('ValidationResult getters', () {
    final mixed = ValidationResult(
      validatedDir: '/proj',
      filesScanned: 7,
      findings: const [
        ValidationFinding(message: 'e', severity: ValidationSeverity.error),
        ValidationFinding(message: 'w1', severity: ValidationSeverity.warning),
        ValidationFinding(message: 'w2', severity: ValidationSeverity.warning),
        ValidationFinding(message: 'i', severity: ValidationSeverity.info),
        ValidationFinding(message: 'n', severity: ValidationSeverity.none),
      ],
    );

    test('severity counts are independent', () {
      expect(mixed.errorCount, 1);
      expect(mixed.warningCount, 2);
      expect(mixed.infoCount, 1);
      expect(mixed.hasErrors, isTrue);
      expect(mixed.hasIssues, isTrue);
    });

    test('clean result counts zero', () {
      const clean = ValidationResult(validatedDir: '/p', findings: []);
      expect(clean.filesScanned, 0);
      expect(clean.errorCount, 0);
      expect(clean.warningCount, 0);
      expect(clean.infoCount, 0);
      expect(clean.hasErrors, isFalse);
      expect(clean.hasIssues, isFalse);
    });

    test('empty report has no summary', () {
      const clean = ValidationResult(validatedDir: '/p', findings: []);
      expect(
        clean.toString(),
        'Zorphy Validation Report\n'
        'Directory: /p\n'
        'Files scanned: 0\n'
        '\n'
        'No issues found.\n',
      );
    });

    test('full report renders findings and summary', () {
      expect(
        mixed.toString(),
        'Zorphy Validation Report\n'
        'Directory: /proj\n'
        'Files scanned: 7\n'
        '\n'
        'ERROR  e\n'
        'WARN   w1\n'
        'WARN   w2\n'
        'INFO   i\n'
        'OK     n\n'
        '\n'
        'Summary: 1 error(s), 2 warning(s), 1 info\n',
      );
    });

    test('error-only summary zeroes other buckets', () {
      final r = ValidationResult(
        validatedDir: '/p',
        findings: const [
          ValidationFinding(message: 'e', severity: ValidationSeverity.error),
        ],
      );
      expect(
        r.toString(),
        endsWith('Summary: 1 error(s), 0 warning(s), 0 info\n'),
      );
    });
  });
}
