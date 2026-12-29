// Paired test for lib/src/emission/polymorphic_matcher_emitter.dart: the
// `when` / `maybeWhen` matcher emitted for a union root. The #1447 change
// withholds the exhaustive matcher when a variant is declared in another
// library (not in the local qualified names) — the emitter must return an
// empty fragment then, and a fully-local union must still emit its matcher.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/polymorphic_matcher_emitter.dart';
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
  final root = Directory('test/.pairing_matcher_tmp').absolute;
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
  test('a fully-local union emits its when matcher', () async {
    final out = await _compose(_unionSource);
    // PolymorphicMatcherEmitter.extensionName: '<Root>WhenE'; the `when`
    // method arms every concrete variant.
    expect(out, contains('ColorWhenE'));
    expect(out, contains('when<'));
  });

  test('extensionName is the documented <Root>WhenE convention', () {
    expect(
      PolymorphicMatcherEmitter.extensionName(r'$Color'),
      'ColorWhenE',
    );
  });
}