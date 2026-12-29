import 'package:build/build.dart';

import 'src/plugin/zorphy_plugin.dart';
import 'src/shared_part_builder.dart';

export 'src/contract_test/zorphy_contract_test_builder.dart'
    show ZorphyContractTestBuilder, zorphyContractTestBuilder;

/// Creates the build_runner builder for Zorphy code generation.
///
/// Since zorphy 3.0.0 this returns a shared-part builder: one colocated
/// `<library>.zorphy.dart` per library (issue #309), written as a plain
/// `build_to: source` output (the v2 shape, carrying the v3 content). It is
/// deliberately not build_runner's `adds_to_library` shared part, which
/// build_runner forces under its reserved `_br_/` tree.
///
/// [zorphyContractTestBuilder] is a separate, opt-in builder: it emits
/// `test/contracts/<library>_zorphy_contract_test.dart` for the archetypes in a
/// library, so the mutation gate's generated-code surface is pinned by tests
/// rather than excluded.
Builder zorphyBuilder(BuilderOptions options) {
  if (options.config.isNotEmpty) {
    final names = options.config.keys.join(', ');
    throw ArgumentError.value(
      options.config,
      'options',
      'Unsupported zorphy builder options: $names',
    );
  }
  return zorphySharedPartBuilder(options);
}

/// Creates the build_runner builder with a [registry] of [ZorphyPlugin]s
/// wired into the production pipeline (issue #1461, option A — wire it up).
///
/// Every emitted class is routed through the registry's typed hooks and the
/// registry's required imports are validated against the owning library; an
/// empty registry produces byte-identical output to [zorphyBuilder].
/// Non-empty [BuilderOptions.config] is still rejected — plugins are supplied
/// as the registry argument, not build options.
Builder zorphyBuilderWithPlugins(
  PluginRegistry registry,
  BuilderOptions options,
) {
  if (options.config.isNotEmpty) {
    final names = options.config.keys.join(', ');
    throw ArgumentError.value(
      options.config,
      'options',
      'Unsupported zorphy builder options: $names',
    );
  }
  return zorphySharedPartBuilder(options, registry: registry);
}
