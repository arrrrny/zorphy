import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// `scripts/mutation_ratchet_report.py` — the ratchet's sweep-report reader.
///
/// The MISSING REPORT row is the only diagnostic a crashed sweep leaves
/// behind, so it must never crash itself: a crashed Dart process can emit
/// bytes that are not valid UTF-8, and the report builder used to read the
/// log with the locale codec, raise `UnicodeDecodeError`, and write no row at
/// all (zorphy#973). The row's pasted log and manifest are also re-grepped for
/// `File:` / `Line:` / `Mutation:` survivors, so their lines must not read as
/// report fields.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/mutation_ratchet_report.py',
  );

  late Directory work;

  setUp(() {
    work = Directory.systemTemp.createTempSync('mutation-ratchet-report-');
  });

  tearDown(() {
    if (work.existsSync()) work.deleteSync(recursive: true);
  });

  /// Runs the report builder and returns the report it appended to.
  ///
  /// [logBytes] and [manifest] are written only when given, so an absent file
  /// is the fallback case; [xmlReport] creates the mutation-out tree only when
  /// given (no directory at all is the "sweep wrote nothing" case).
  String build({
    List<int>? logBytes,
    String? manifest,
    String status = '137',
    String? xmlReport,
  }) {
    final outdir = Directory('${work.path}/mutation-out');
    if (xmlReport != null) {
      outdir.createSync();
      File('${outdir.path}/group-0.xml').writeAsStringSync(xmlReport);
    }
    final report = File('${work.path}/report.txt')..writeAsStringSync('');
    final log = File('${work.path}/sweep.log');
    if (logBytes != null) log.writeAsBytesSync(logBytes);
    final manifestFile = File('${work.path}/batch.xml');
    if (manifest != null) manifestFile.writeAsStringSync(manifest);

    final result = Process.runSync('python3', [
      script.path,
      outdir.path,
      report.path,
      status,
      log.path,
      manifestFile.path,
    ]);

    expect(
      result.exitCode,
      0,
      reason: 'report builder failed: ${result.stderr}',
    );
    return report.readAsStringSync();
  }

  /// A crashed sweep's log: 50 plain lines, with arbitrary bytes on line 25.
  List<int> crashLog() {
    final bytes = <int>[];
    for (var i = 1; i <= 50; i++) {
      if (i == 25) bytes.addAll([0xff, 0xfe]);
      bytes.addAll(ascii.encode('log-${i.toString().padLeft(2, '0')}\n'));
    }
    return bytes;
  }

  group('the MISSING REPORT row', () {
    test('a non-UTF-8 crash log still yields the row', () {
      // The old builder raised UnicodeDecodeError here and wrote nothing, so
      // the failure the row exists to explain came back as a traceback.
      final report = build(
        logBytes: crashLog(),
        manifest: '<mutations>\n  <file>lib/src/a.dart</file>\n</mutations>\n',
      );

      expect(report, contains('MISSING REPORT'));
      expect(report, contains('Sweep exit: 137'));
      expect(report, contains('<file>lib/src/a.dart</file>'));
    });

    test('only the last 40 log lines are kept', () {
      final report = build(logBytes: crashLog(), manifest: '<mutations/>\n');

      expect(RegExp(r'log-\d\d').allMatches(report).length, 40);
      expect(report, contains('log-50'));
      expect(report, isNot(contains('log-10')));
    });

    test('an absent log and manifest fall back to named placeholders', () {
      final report = build();

      expect(report, contains('(no sweep log)'));
      expect(report, contains('(no manifest)'));
    });

    test('pasted lines cannot masquerade as report fields', () {
      // The survivors printout greps the report for `^File:` / `^Line:` /
      // `^Mutation:`; a crash log line carrying one of those prefixes would
      // read as a finding.
      final report = build(
        logBytes: ascii.encode('File: not a finding\n'),
        manifest: 'Line: not a finding\n',
      );

      expect(
        report,
        isNot(contains(RegExp(r'^File: not a finding', multiLine: true))),
      );
      expect(
        report,
        isNot(contains(RegExp(r'^Line: not a finding', multiLine: true))),
      );
      expect(report, contains('  File: not a finding'));
      expect(report, contains('  Line: not a finding'));
    });
  });

  group('a sweep that wrote a report', () {
    test('surviving mutants are emitted and no MISSING REPORT is added', () {
      final report = build(
        xmlReport:
            '<mutations version="1.2">\n'
            '  <testcase name="m1">\n'
            '    <failure>File: lib/src/a.dart\nLine: 3\n'
            'Mutation: Arithmetic</failure>\n'
            '  </testcase>\n'
            '  <testcase name="m2"/>\n'
            '</mutations>\n',
      );

      expect(report, contains('Mutation: Arithmetic'));
      expect(report, isNot(contains('MISSING REPORT')));
    });
  });
}
