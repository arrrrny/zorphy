// TDD for issue #1461 (option A): a REAL build_runner end-to-end test. The
// production builder `zorphyBuilderWithPlugins(PluginRegistry, BuilderOptions)`
// drives the actual shared-part build over a fixture library, and the plugin's
// transform reaches the generated part; an EMPTY registry produces byte-identical
// output to the plain `zorphyBuilder`.
//
// RED first: `zorphyBuilderWithPlugins` does not exist.

import 'package:analyzer/dart/element/element.dart';
import 'package:code_builder/code_builder.dart';

import 'dart:io';

import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';
import 'package:zorphy/src/plugin/plugin_context.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';

import '../support/shared_part_builder_harness.dart';

/// Tags every class it is given with a doc comment carrying its clean name, so
/// the test proves the composer routed a real emitted class through the
/// registry and into the generated part.
final class _TaggingPlugin extends ZorphyPlugin {
  const _TaggingPlugin();

  @override
  Class transformClass(Class spec, PluginContext context) => spec.rebuild(
    (b) => b.docs.add('/// plugin-tagged: ${context.cleanName}'),
  );
}

const String _fixtureSource = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
class \$Product {
  \$Product({required this.id, required this.name});
  String id;
  String name;
}
''';

void main() {
  late Directory tempDir;
  late LibraryElement root;

  Future<String> buildWith(Builder builder) async {
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/nodes.dart': 'd1',
    });
    await builder.build(buildStep);
    final written = buildStep.written['lib/nodes.zorphy.dart'];
    expect(written, isNotNull, reason: 'builder wrote no part output');
    return written!;
  }

  setUp(() async {
    tempDir = makeSharedPartFixtureDir('test/.plugin_builder_tmp');
    File('${tempDir.path}/nodes.dart').writeAsStringSync(_fixtureSource);
    root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test(
    'zorphyBuilderWithPlugins routes a plugin transform into the part',
    () async {
      final registry = PluginRegistry([const _TaggingPlugin()]);
      final out = await buildWith(
        zorphyBuilderWithPlugins(registry, BuilderOptions.empty),
      );

      expect(out, contains('/// plugin-tagged: Product'));
    },
  );

  test(
    'an empty registry via zorphyBuilderWithPlugins equals zorphyBuilder',
    () async {
      final plain = await buildWith(zorphyBuilder(BuilderOptions.empty));
      final withEmptyRegistry = await buildWith(
        zorphyBuilderWithPlugins(const PluginRegistry(), BuilderOptions.empty),
      );

      expect(
        withEmptyRegistry,
        equals(plain),
        reason:
            'an empty registry must be the identity end-to-end '
            '(#386 acceptance, #1461 wiring)',
      );
    },
  );

  test('zorphyBuilderWithPlugins still rejects non-empty options config', () {
    expect(
      () => zorphyBuilderWithPlugins(
        const PluginRegistry(),
        const BuilderOptions({'unknown_opt': true}),
      ),
      throwsArgumentError,
    );
  });
}
