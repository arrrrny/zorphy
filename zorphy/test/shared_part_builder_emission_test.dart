// Pair test for zorphy/lib/src/shared_part_builder_emission.dart (AGENTS.md
// §3.9). The file's own logic is the #1358 language-version choice in
// `canonicalFormatVersion`, which `_format` uses to pick the formatter's
// language version. The end-to-end behaviour — a 3.11 consumer receiving the
// repo-canonical split output instead of the collapsed 3.11 pub form — is
// pinned by `test/emission/issue_1358_emitter_format_test.dart` and the
// updated #1232 case in `test/emission/shared_part_builder_format_test.dart`.

@Timeout(Duration(minutes: 2))
library;

import 'package:dart_style/dart_style.dart';
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

void main() {
  group('canonicalFormatVersion (#1358)', () {
    test('a 3.12 consumer formats at 3.13 (below the divergence point)', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 12)),
        Version.parse('3.13.0'),
      );
    });

    test('a 3.11 consumer formats at 3.13', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 11)),
        Version.parse('3.13.0'),
      );
    });

    test('leaves a 3.13 consumer at 3.13', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 13)),
        Version.parse('3.13.0'),
      );
    });

    test('leaves a 3.14 consumer at 3.14', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 14)),
        Version.parse('3.14.0'),
      );
    });

    test('leaves a 4.0 consumer at 4.0 (no downward bump)', () {
      expect(
        canonicalFormatVersion(LanguageVersion(4, 0)),
        Version.parse('4.0.0'),
      );
    });

    test('falls back to latest when the language version is unknown', () {
      expect(
        canonicalFormatVersion(null),
        DartFormatter.latestLanguageVersion,
      );
    });
  });
}