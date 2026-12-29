// Paired test for lib/src/emission/polymorphic_class_emitter/variant_fields.dart:
// the variant field plumbing — the `fromTrusted` constructors / variant
// factories a polymorphic union emits, with inherited fields included. Exercises
// the private part through the public ArchetypeComposer facade.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

const _unionSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion()
abstract class $Color {
  factory $Color.red() = $ColorRed;
  factory $Color.blue() = $ColorBlue;
}

class $ColorRed implements $Color {
  const $ColorRed();
}

class $ColorBlue implements $Color {
  final int code;
  const $ColorBlue(this.code);
}
''';

Future<String> _compose(String source) async {
  final root = Directory('test/.pairing_variant_tmp').absolute;
  root.createSync(recursive: true);
  addTearDown(() => root.deleteSync(recursive: true));
  final fixture = root.createTempSync('fixture_');
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved = await collection
      .contextFor(path)
      .currentSession
      .getResolvedLibrary(path) as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

void main() {
  test('a union emits its variants with fromTrusted factories', () async {
    final out = await _compose(_unionSource);
    // _variantFieldsFor / the variant factories emit a `fromTrusted` factory per
    // concrete variant so a forwarded body can construct it with inherited
    // fields included.
    expect(out, contains('fromTrusted'));
    expect(out, contains('ColorRed'));
    expect(out, contains('ColorBlue'));
  });
}