/// Zorphy - Modern code generation for Dart/Flutter
///
/// This library provides a complete solution for generating
/// boilerplate code like copyWith, JSON serialization, equality,
/// toString, and more.
library zorphy;

// Cross-emitter wire-kind vocabulary (shared by the wire-capability matrix
// drift gate): https://github.com/arrrrny/zorphy/issues/316
export 'src/emission/wire_kind.dart';

export 'package:zorphy_annotation/zorphy_annotation.dart';

// CLI module - Entity creation utilities
export 'src/cli/entity_creator.dart';
export 'src/cli/models/entity_config.dart';
export 'src/cli/utils/naming_utils.dart';

// v2 -> v3 migration codemod (ISSUE-019)
export 'src/migration/v3_codemod.dart';

// Typed v3 plugin pipeline (issue #386, ZRP-013): third-party plugins inspect
// archetypes through `PluginContext` and transform emitted specs through
// `ZorphyPlugin` / `PluginRegistry`.
export 'src/plugin/plugin_context.dart';
export 'src/plugin/zorphy_plugin.dart';
