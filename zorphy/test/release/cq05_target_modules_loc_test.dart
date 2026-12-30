/// Acceptance guard for #1581 (CQ05): the six named modules must sit under
/// the 450 LOC ceiling with the `builder_core.dart` monolith split into its
/// replacement parts (all under 450).
///
/// This is the red→green record for the chore: before the split the five
/// monoliths are 503–581 LOC (red); after the split every module is under 450.
library;

import 'dart:io';

import 'package:test/test.dart';

/// Repo-relative root, resolved from the package checkout (`zorphy/` → `..`).
const String repoRoot = '..';

/// The 450 LOC acceptance ceiling from the issue.
const int locCeiling = 450;

/// The five named monoliths that must each drop below the ceiling.
const List<String> targetModules = <String>[
  'zorphy/lib/src/cli/entity_creator.dart',
  'zorphy_migrator/lib/src/mapping.dart',
  'zorphy/lib/validator.dart',
  'zorphy/lib/src/emission/json_pointer_emitter.dart',
  'zorphy/lib/src/cli/entity_creator/field_helpers.dart',
];

/// `builder_core.dart` was split under the LOC ceiling by #1501 into these
/// replacement parts; each must be under the ceiling (the monolith itself is
/// gone, so there is no single file to measure).
const List<String> builderCoreParts = <String>[
  'zorphy/lib/src/shared_part_builder/builder_core_build.dart',
  'zorphy/lib/src/shared_part_builder/builder_core_graph.dart',
  'zorphy/lib/src/shared_part_builder/builder_core_support.dart',
];

int _lineCount(String relativePath) {
  final file = File('$repoRoot/$relativePath');
  if (!file.existsSync()) return -1;
  final content = file.readAsStringSync();
  if (content.isEmpty) return 0;
  final lines = content.split('\n').length;
  return content.endsWith('\n') ? lines - 1 : lines;
}

void main() {
  group('CQ05 #1581: target modules are under the 450 LOC ceiling', () {
    for (final module in targetModules) {
      test('${module.split('/').last} is < $locCeiling LOC', () {
        final lines = _lineCount(module);
        expect(
          lines,
          greaterThanOrEqualTo(0),
          reason: '$module is missing from the checkout',
        );
        expect(
          lines,
          lessThan(locCeiling),
          reason:
              '$module is $lines LOC; the #1581 ceiling is '
              '$locCeiling — split it into focused parts under 400 LOC each',
        );
      });
    }

    test('builder_core.dart monolith is gone; every replacement part is '
        '< $locCeiling LOC', () {
      final monolith = File(
        '$repoRoot/'
        'zorphy/lib/src/shared_part_builder/builder_core.dart',
      );
      expect(
        monolith.existsSync(),
        isFalse,
        reason:
            'builder_core.dart must not exist as a monolith after #1581; '
            'its responsibility lives in the builder_core_*.dart parts',
      );
      for (final part in builderCoreParts) {
        final lines = _lineCount(part);
        expect(lines, greaterThanOrEqualTo(0), reason: '$part is missing');
        expect(
          lines,
          lessThan(locCeiling),
          reason: '$part is $lines LOC; the #1581 ceiling is $locCeiling',
        );
      }
    });
  });
}
