import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// The lint baseline is ONE contract across the three packages (issue #1199):
/// `package:lints/recommended` plus the dead/unused-code promotions and the
/// async/resource-lifecycle rules. A package that drifts from it silently
/// loses diagnostics the others enforce, so the three files are asserted
/// together here instead of being reviewed by eye.
void main() {
  final repoRoot = _repoRoot();

  Map<Object?, Object?> optionsOf(String package) {
    final file = File('$repoRoot/$package/analysis_options.yaml');
    return loadYaml(file.readAsStringSync()) as YamlMap;
  }

  const packages = ['zorphy_annotation', 'zorphy', 'zorphy_migrator'];
  const lifecycleRules = [
    'unawaited_futures',
    'discarded_futures',
    'cancel_subscriptions',
    'close_sinks',
    'unnecessary_this',
  ];

  for (final package in packages) {
    group('$package/analysis_options.yaml', () {
      test('includes the lints recommended baseline', () {
        expect(optionsOf(package)['include'], 'package:lints/recommended.yaml');
      });

      test('promotes dead and unused code to errors', () {
        final analyzer = optionsOf(package)['analyzer'] as YamlMap;
        final errors = analyzer['errors'] as YamlMap?;
        expect(errors?['dead_code'], 'error');
        expect(errors?['unused_import'], 'error');
        expect(errors?['unused_local_variable'], 'error');
      });

      test('keeps the strict language flags', () {
        final analyzer = optionsOf(package)['analyzer'] as YamlMap;
        final language = analyzer['language'] as YamlMap;
        expect(language['strict-casts'], isTrue);
        expect(language['strict-raw-types'], isTrue);
        expect(language['strict-inference'], isTrue);
      });

      test('enables the lifecycle rules and keeps avoid_dynamic_calls', () {
        final linter = optionsOf(package)['linter'] as YamlMap;
        final rules = (linter['rules'] as YamlList).cast<String>().toSet();
        expect(rules, containsAll(lifecycleRules));
        expect(rules, contains('avoid_dynamic_calls'));
      });
    });
  }
}

/// The monorepo root: the nearest ancestor of the working directory that holds
/// the three package checkouts. Anchoring on the tree instead of `../` keeps
/// the test correct whether it runs from `zorphy/` (the usual case) or the
/// repository root.
String _repoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = dir;
    if (File('${candidate.path}/zorphy/pubspec.yaml').existsSync() &&
        File('${candidate.path}/zorphy_annotation/pubspec.yaml').existsSync() &&
        File('${candidate.path}/zorphy_migrator/pubspec.yaml').existsSync()) {
      return candidate.path;
    }
    final parent = candidate.parent;
    if (parent.path == candidate.path) {
      throw StateError(
        'Could not locate the zorphy monorepo root above '
        '${Directory.current.absolute.path}',
      );
    }
    dir = parent;
  }
}
