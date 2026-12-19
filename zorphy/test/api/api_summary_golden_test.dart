// Two full `apiSummary` resolutions run here (setUpAll + the byte-identity
// test), each an analyzer pass over the package. The default 30 s per-test
// timeout is host load, not a verdict (Hard Rule 4): a contended host timed it
// out twice while the standalone regeneration was correct. The assertions are
// deterministic; only the clock needed headroom.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:api_summary/api_summary.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Public-API golden gate — issue #807.
///
/// zorphy *is* a public-API generator: its product is the surface it exports.
/// `api.txt` is that surface in one artifact — every exported `lib/` declaration
/// plus the `pubspec.yaml` sections that form a consumer's contract
/// (`environment`, the runtime `dependencies` the public API references, and
/// `executables`) — so an accidental change lands as a reviewable diff instead
/// of quietly, and a deliberate one is visible in review.
///
/// Regenerate with `tool/api_summary_regenerate.sh` (or, equivalently,
/// `dart run api_summary --write`) from the package root.
void main() {
  // No `allowNonPublicTypes` opt-out: the exported surface names no
  // `lib/src/` type since issue #1113 hid the three that used to leak
  // (`ContractTestAstEmitter`, `ZorphyContractExtractor`, `ZorphyNodeIr`), so
  // a new non-public reference is a regression this gate must fail on.
  const customizer = ApiSummaryCustomizer();

  late Directory tempDir;

  /// Where regeneration wrote its output: the assertions below read the bytes
  /// on disk, not the in-memory string, so the write path is covered too.
  late File regenerated;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('zorphy-api-807-');
    final summary = await apiSummary(
      Directory.current.path,
      customizer: customizer,
    );
    // Rendered exactly as `dart run api_summary --write` renders it, so the
    // comparison below is against the same bytes a contributor would commit.
    regenerated = File(p.join(tempDir.path, 'api.txt'))
      ..writeAsStringSync(ApiSummaryFormat.text.format(summary));
  });

  tearDownAll(() => tempDir.deleteSync(recursive: true));

  test('the committed api.txt is the API this tree generates', () {
    final committed = File('api.txt');
    expect(
      committed.existsSync(),
      isTrue,
      reason:
          'api.txt is committed at the package root; generate it with '
          '`tool/api_summary_regenerate.sh`.',
    );

    final expected = committed.readAsStringSync();
    final actual = regenerated.readAsStringSync();
    if (actual == expected) return;

    fail(
      'api.txt does not match the public API this tree generates.\n\n'
      '${_lineDiff(expected, actual)}\n\n'
      'A public API change is a product change: either it is unintended, or it '
      'is intended and belongs in this diff.\n'
      'To update the golden file, run:\n'
      '  tool/api_summary_regenerate.sh\n'
      '(or: dart run api_summary --write)',
    );
  });

  test('regeneration is a no-op on a clean tree (byte-identical)', () async {
    final again = await apiSummary(
      Directory.current.path,
      customizer: customizer,
    );
    expect(
      ApiSummaryFormat.text.format(again),
      regenerated.readAsStringSync(),
      reason:
          'Two regenerations of an unchanged tree must be byte-identical — a '
          'non-deterministic summary would flag every unrelated PR.',
    );
  });

  test('the summary pins the external contract the version policy governs', () {
    final generated = regenerated.readAsStringSync();
    final pubspec =
        loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;

    // `environment`: the SDK floor (chain position 1, `specs/810-sdk-floor-3-13`)
    // is part of the contract, so the artifact must carry it — caret-normalized
    // from the pubspec's `>=x.y.z <4.0.0` bound, never hardcoded here, so a
    // deliberate floor bump regenerates the golden instead of reddening the gate.
    final sdk = (pubspec['environment'] as YamlMap)['sdk'] as String;
    final floor = RegExp(r'^>=(\d+\.\d+\.\d+)').firstMatch(sdk)?.group(1);
    expect(
      floor,
      isNotNull,
      reason: 'pubspec.yaml must floor the SDK as >=x.y.z',
    );
    expect(generated.split('\n').take(2), [
      'environment:',
      '  sdk: ^$floor',
    ], reason: 'api.txt must pin the declared SDK floor as its first section');

    // `dependencies`: the runtime constraint on `zorphy_annotation` (the
    // version policy's other governed field) is rendered on every referenced
    // library header, so every one of those headers must carry the constraint
    // the pubspec declares — read from the pubspec, so a release bump only
    // regenerates the golden.
    final annotationConstraint =
        (pubspec['dependencies'] as YamlMap)['zorphy_annotation'] as String;
    final annotationHeaders = generated
        .split('\n')
        .where((line) => line.startsWith('package:zorphy_annotation/'))
        .toList();
    expect(annotationHeaders, isNotEmpty);
    for (final header in annotationHeaders) {
      expect(
        header,
        endsWith('($annotationConstraint):'),
        reason:
            'every referenced zorphy_annotation header must carry the declared '
            'constraint $annotationConstraint',
      );
    }

    // `executables`: what `dart run` and `dart install` expose to a consumer.
    for (final executable in ['zorphy', 'zorphy_mcp_server', 'migrate_v3']) {
      expect(
        generated,
        contains(RegExp('^ {2}$executable(: |\$)', multiLine: true)),
        reason: 'the `$executable` executable must be summarized',
      );
    }
  });
}

/// A compact unified-style diff of the first differing span, modelled on the one
/// `api_summary`'s own golden helper prints: strips the matching leading and
/// trailing lines, then lists up to 20 `-`/`+` lines around the divergence so a
/// 1,300-line summary reports the one line that moved.
String _lineDiff(String expected, String actual) {
  final expectedLines = expected.split('\n');
  final actualLines = actual.split('\n');

  var prefix = 0;
  final shortest = expectedLines.length < actualLines.length
      ? expectedLines.length
      : actualLines.length;
  while (prefix < shortest && expectedLines[prefix] == actualLines[prefix]) {
    prefix++;
  }

  var expectedEnd = expectedLines.length;
  var actualEnd = actualLines.length;
  while (expectedEnd > prefix &&
      actualEnd > prefix &&
      expectedLines[expectedEnd - 1] == actualLines[actualEnd - 1]) {
    expectedEnd--;
    actualEnd--;
  }

  final removed = expectedLines.sublist(prefix, expectedEnd);
  final added = actualLines.sublist(prefix, actualEnd);
  const limit = 20;

  final buffer = StringBuffer('@@ line ${prefix + 1} @@\n');
  for (final line in removed.take(limit)) {
    buffer.writeln('-$line');
  }
  if (removed.length > limit) {
    buffer.writeln('-… ${removed.length - limit} more removed lines');
  }
  for (final line in added.take(limit)) {
    buffer.writeln('+$line');
  }
  if (added.length > limit) {
    buffer.writeln('+… ${added.length - limit} more added lines');
  }
  return buffer.toString().trimRight();
}
