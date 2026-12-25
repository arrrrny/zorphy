// Decomposition guard for issue #1347: the extractor's private logic must live
// in the cohesive sibling parts under `lib/src/contract_test/zorphy_contract_extractor/`
// and the root must stay a thin facade, with every file under the 600-LOC
// ceiling. This is the structural red-green for the split: against the pre-split
// tree the part files do not exist and the root defines the moved methods, so
// these assertions fail; after the split they hold.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:test/test.dart';

/// The package root (the directory holding `pubspec.yaml` with `name: zorphy`),
/// resolved by walking up from the cwd so the assertions hold however the
/// package's tests are launched.
Directory _packageRoot() {
  var dir = Directory.current;
  while (true) {
    final pubspec = File('${dir.path}/pubspec.yaml');
    if (pubspec.existsSync() &&
        pubspec.readAsStringSync().contains('name: zorphy')) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'could not locate the zorphy package root from ${dir.path}',
      );
    }
    dir = parent;
  }
}

String _read(String relative) =>
    File('${_packageRoot().path}/$relative').readAsStringSync();

void main() {
  const rootLib = 'lib/src/contract_test/zorphy_contract_extractor.dart';
  const fieldPart =
      'lib/src/contract_test/zorphy_contract_extractor/field_extraction.dart';
  const variantPart =
      'lib/src/contract_test/zorphy_contract_extractor/variant_extraction.dart';
  const ceiling = 600;

  // The moved private method definitions, by their full signature. The facade
  // must not declare these any more; the parts must.
  const movedInFields = <String>[
    'List<ZorphyContractFieldSpec> _fields(',
    'ZorphyContractFieldSpec _fieldSpec(',
    'String? _typeOverrideFor(',
    'List<String> _pointerPaths(',
  ];
  const movedInVariants = <String>[
    'List<ClassElement> _unionMembers(',
    'ZorphyContractVariantSpec _variant(',
    'ZorphyContractVariantSpec? _nestedVariant(',
  ];

  test('split: the two cohesive part files exist under the subdirectory', () {
    expect(
      File('${_packageRoot().path}/$fieldPart').existsSync(),
      isTrue,
      reason: 'field_extraction.dart part missing — the split is not applied',
    );
    expect(
      File('${_packageRoot().path}/$variantPart').existsSync(),
      isTrue,
      reason: 'variant_extraction.dart part missing — the split is not applied',
    );
  });

  test('split: the root is a facade — it declares no moved private method', () {
    final root = _read(rootLib);
    for (final signature in [...movedInFields, ...movedInVariants]) {
      expect(
        root,
        isNot(contains(signature)),
        reason: 'the facade still defines $signature — it should be in a part',
      );
    }
    // The facade declares the parts and keeps the public entry points.
    expect(
      root,
      contains("part 'zorphy_contract_extractor/field_extraction.dart';"),
    );
    expect(
      root,
      contains("part 'zorphy_contract_extractor/variant_extraction.dart';"),
    );
    expect(root, contains('List<ZorphyContractSpec> extractFromLibrary('));
    expect(root, contains('ZorphyContractSpec? extractFromClass('));
  });

  test('split: each part holds its moved methods as extension members', () {
    final fields = _read(fieldPart);
    final variants = _read(variantPart);
    expect(
      fields,
      contains(
        'extension _ZorphyContractExtractorFields on ZorphyContractExtractor',
      ),
    );
    expect(
      variants,
      contains(
        'extension _ZorphyContractExtractorVariants on ZorphyContractExtractor',
      ),
    );
    for (final signature in movedInFields) {
      expect(
        fields,
        contains(signature),
        reason: '$signature missing from the fields part',
      );
    }
    for (final signature in movedInVariants) {
      expect(
        variants,
        contains(signature),
        reason: '$signature missing from the variants part',
      );
    }
  });

  test('split: every file is under the 600-LOC ceiling', () {
    for (final path in [rootLib, fieldPart, variantPart]) {
      final lines = _read(path).split('\n').length;
      expect(
        lines,
        lessThanOrEqualTo(ceiling),
        reason: '$path is $lines lines, over the 600-LOC ceiling',
      );
    }
  });
}
