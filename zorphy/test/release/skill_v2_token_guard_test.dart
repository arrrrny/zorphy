library;

import 'dart:io';

import 'package:test/test.dart';

/// Regression gate for issue #1442: `zorphy/SKILL.md` must be a clean
/// v3-only reference. The v2 tokens below were removed from the shipped v3
/// surface; their reintroduction anywhere in the skill is a real API
/// regression that `dart analyze` cannot see (it is prose, not code).
///
/// Release tests run with the `zorphy/` package root as cwd (see
/// `.github/workflows/dart.yml`), so `SKILL.md` resolves to `zorphy/SKILL.md`.

void main() {
  group('SKILL.md is v3-only (#1442)', () {
    late String skill;

    setUpAll(() {
      final skillPath = File('SKILL.md');
      expect(
        FileSystemEntity.typeSync(skillPath.path),
        isNot(FileSystemEntityType.notFound),
        reason:
            'zorphy/SKILL.md must exist (release tests run from the '
            'zorphy package root)',
      );
      skill = skillPath.readAsStringSync();
    });

    test('the skill is not emptied', () {
      expect(skill.trim(), isNotEmpty);
    });

    test('no removed v2 tokens remain', () {
      const forbidden = <String>[
        '@Zorphy(',
        'generateJson',
        '.g.dart',
        'patchWith',
        '--delete-conflicting-outputs',
      ];
      final hits = <String>[];
      for (final token in forbidden) {
        final idx = skill.indexOf(token);
        if (idx != -1) {
          hits.add('"$token" at offset $idx');
        }
      }
      expect(
        hits,
        isEmpty,
        reason: 'removed v2 tokens still in SKILL.md: $hits',
      );
    });
  });
}
