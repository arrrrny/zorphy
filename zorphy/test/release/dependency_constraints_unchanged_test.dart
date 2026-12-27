import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

Map<String, String> _parseDependencies(
  YamlMap pubspec, [
  String key = 'dependencies',
]) {
  final deps = pubspec[key] as YamlMap?;
  if (deps == null) return <String, String>{};
  final result = <String, String>{};
  for (final entry in deps.entries) {
    final k = entry.key as String;
    final v = entry.value;
    if (v is String) {
      result[k] = v;
    }
  }
  return result;
}

void main() {
  group('3.0.0 dependency constraint pins', () {
    test('zorphy and zorphy_annotation pin the 3.0.0 dependency constraints', () {
      final zorphyYaml =
          loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
      final annotationYaml = loadYaml(
        File('../zorphy_annotation/pubspec.yaml').readAsStringSync(),
      ) as YamlMap;

      final zorphyDeps = _parseDependencies(zorphyYaml);
      final zorphyDevDeps = _parseDependencies(zorphyYaml, 'dev_dependencies');
      final annotationDeps = _parseDependencies(annotationYaml);
      final annotationDevDeps = _parseDependencies(
        annotationYaml,
        'dev_dependencies',
      );

      final expectedZorphyDeps = <String, String>{
        // The internal constraint names the release being cut: publish.sh
        // raises it (and this record) in the release commit, before the
        // pre-publish gate, so the published artifact never carries a floor
        // older than the annotation APIs its generated code uses (#1226).
        'zorphy_annotation': '^3.11.7',
        'analyzer': '^14.0.0',
        'build': '>=4.0.4 <6.0.0',
        'source_gen': '^4.3.1',
        'path': '^1.9.1',
        'collection': '^1.19.1',
        'code_builder': '^4.10.0',
        'dart_style': '^3.1.1',
        'args': '^2.6.0',
        'glob': '^2.1.2',
        'watcher': '^1.1.1',
        'meta': '>=1.17.0 <2.0.0',
        // #585 imports both directly from `lib/` (shared_part_builder reads
        // the consumer's formatter language version): a transitive
        // `package_config` and a dev-only `pub_semver` make `dart pub
        // publish` refuse the package, so both are real dependencies now.
        // A range, not a caret: `package_config` 3.0.0 is the current major
        // (#1043) and the only API this package touches is the one
        // `BuildStep.packageConfig` hands back, so both majors serve
        // `sharedPartBuilder`'s language-version read. A caret would pin every
        // consumer to the 2.x line for no reason.
        'package_config': '>=2.2.0 <4.0.0',
        'pub_semver': '^2.2.0',
        // #1372: the emitter reads the consumer's analysis_options.yaml at
        // runtime, so yaml moved from dev_dependencies to a real dependency;
        // pin it here (it is no longer a dev dependency).
        'yaml': '^3.1.3',
        // #1269: non-fatal code-generation diagnostics (a skipped
        // member/constructor) go through `package:logging` instead of raw
        // `print`, so a build integration or a test can route them. It is
        // already in the resolution as a transitive dependency.
        'logging': '^1.3.0',
        // #1372: a real direct dependency (shared_part_builder.dart imports
        // package:yaml for the trailing-commas read), so it belongs in the
        // frozen set like its neighbours.
        'yaml': '^3.1.3',
      };

      final expectedAnnotationDeps = <String, String>{
        // Layer 0 is `crypto` + `meta` only (#1027): `crypto` stays because
        // `ZorphyIntentDigest` needs SHA-256 over the canonical intent
        // payload, and `meta` is re-exported (#274) so a migrated consumer's
        // `@protected` / `@immutable` keep compiling. `json_annotation` was
        // removed with the v2-residue cleanup: the generator still reads
        // `@JsonKey` by analyzer URI, but a consumer imports it itself. The
        // former `collection` / `quiver` deps stay removed too.
        'crypto': '^3.0.7',
        'meta': '^1.17.0',
      };

      final expectedZorphyDevDeps = <String, String>{
        // 2.17.2 implements the ResourceProvider.provider getter analyzer
        // 14.8.0 requires; 2.17.1 fails the contract resolver tests.
        'build_runner': '^2.17.2',
        'json_serializable': '^6.14.0',
        'json_annotation': '^4.12.0',
        'test': '^1.31.1',
        // issue #1213: the scoped mutation sweep uses the published drop-in
        // replacement, which retains the `mutation_test` executable.
        'zuraffa_mutation_test': '^2.0.7',
        // The shared merge gate (dev-only): `scripts/mutation_gate.sh` is an
        // adapter over it, so zorphy, zuraffa_core and zuraffa_codegen run one
        // model instead of three forked scripts. A 0.x caret cannot cross the
        // minor, so the pin moves with each released gate line.
        'zuraffa_mutation_gate': '^0.19.0',
        // `build_test` resolves annotations in memory for the
        // `zorphy_contract_test` builder suite (`test/contract_test/`), so the
        // archetype-extraction tests never need a real pub resolution.
        'build_test': '^3.5.23',
        // The shared-part test harness fakes `BuildStep.digest` with
        // `crypto`'s `Digest`, so the cache/resolve tests need it resolved
        // (dev-only; `lib/` never imports it).
        'crypto': '^3.0.8',
        // issue #808: validates the fenced `dart` samples in README.md
        // against the example/ sources they cite (dev-only).
        'snippets': '^0.9.0',
        // issue #807: generates the committed `api.txt` public-API golden
        // that guards the exported surface (dev-only).
        'api_summary': '^1.3.1',
        // issue #809: the official Dart benchmark harness. The cost guards
        // measure a `BenchmarkBase` body (100 ms warm-up, then repeated
        // fixed-window exercises) instead of a one-shot `Stopwatch` reading,
        // so a guard's verdict comes from many calls, not one (dev-only —
        // `benchmark/` is never imported from `lib/`).
        'benchmark_harness': '^2.4.1',
        // issue #1199: the A+ analysis baseline (dev-only).
        'lints': '^6.1.0',
      };

      // issue #176 added the first dev dependency this package has: the v3
      // archetype test suite needs `package:test` to run. 20 of this package's
      // 22 sources are swept by `zorphy`'s manifest, whose test command reads
      // them, so no second manifest and no second engine are installed here.
      //
      // issue #1113 added the second: `api_summary` generates and checks
      // `zorphy_annotation`'s own `api.txt` public-API golden, read by
      // `test/api_summary_golden_test.dart`. It is dev-only, like `test`.
      final expectedAnnotationDevDeps = <String, String>{
        // #1349: the shared CI engine pin (scripts/zci_engine.sh) — dev-only.
        'zuraffa_ci': '^1.5.7',
        'api_summary': '^1.3.1',
        // issue #1199: the A+ analysis baseline (dev-only).
        'lints': '^6.1.0',
        'test': '^1.33.0',
      };

      expect(zorphyDeps, expectedZorphyDeps);
      expect(zorphyDevDeps, expectedZorphyDevDeps);
      expect(annotationDeps, expectedAnnotationDeps);
      expect(annotationDevDeps, expectedAnnotationDevDeps);
    });
  });
}
