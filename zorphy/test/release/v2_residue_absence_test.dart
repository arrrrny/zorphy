/// Regression gate for the 3.9.0 cleanup (#1027): the deprecated v2 residue
/// is removed, never quietly re-introduced.
///
/// Every symbol pinned here was `@Deprecated` with a removal version, and
/// layer 0 (`zorphy_annotation`) must stay at `crypto` + `meta` only. A
/// leftover file, a re-added barrel export, or a resurrected dependency is a
/// real API regression that `dart analyze` does not see (the code still
/// compiles) — only an absence assertion catches it.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('the deprecated v2 surface is gone (#1027)', () {
    test('the removed sources no longer ship', () {
      const removed = <String>[
        '../zorphy_annotation/lib/src/List_E.dart',
        '../zorphy_annotation/lib/src/opt.dart',
        '../zorphy_annotation/lib/src/merge_mode.dart',
        'lib/src/merge',
      ];
      final present = removed
          .where(
            (path) =>
                FileSystemEntity.typeSync(path) !=
                FileSystemEntityType.notFound,
          )
          .toList();
      expect(present, isEmpty, reason: 'v2 residue still present: $present');
    });

    test('the barrels no longer export the removed surface', () {
      final annotationBarrel = _read('../zorphy_annotation/lib/zorphy.dart');
      expect(annotationBarrel, isNot(contains('src/List_E.dart')));
      expect(annotationBarrel, isNot(contains('src/opt.dart')));
      expect(
        annotationBarrel,
        isNot(contains('package:json_annotation/json_annotation.dart')),
      );

      final annotationOnlyBarrel = _read(
        '../zorphy_annotation/lib/zorphy_annotation.dart',
      );
      expect(annotationOnlyBarrel, isNot(contains('src/merge_mode.dart')));

      expect(_read('lib/zorphy.dart'), isNot(contains('src/merge/merge.dart')));
    });

    test(
      'the legacy Patch<T> and ZorphyScalarKeyAccess declarations are gone',
      () {
        expect(
          _read('../zorphy_annotation/lib/src/patch.dart'),
          isNot(contains('abstract class Patch<T>')),
        );
        expect(
          _read('../zorphy_annotation/lib/src/zorphy_entity_descriptor.dart'),
          isNot(contains('ZorphyScalarKeyAccess')),
        );
      },
    );

    test('zorphy_annotation depends only on crypto and meta', () {
      final pubspec =
          loadYaml(_read('../zorphy_annotation/pubspec.yaml')) as YamlMap;
      final dependencies =
          (pubspec['dependencies'] as YamlMap?)?.keys.toList() ?? <Object?>[];
      expect(dependencies.map((name) => name.toString()).toSet(), <String>{
        'crypto',
        'meta',
      });
    });
  });
}
