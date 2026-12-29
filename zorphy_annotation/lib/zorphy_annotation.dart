/// Zorphy Annotation - Annotations for code generation
///
/// This library provides annotations used by the Zorphy code generator
/// to create clean class definitions with advanced features.
///
/// The v3 archetypes (issue #176) are the only class annotations:
/// - @ZorphyEntity - an aggregate/event root with its own identity
/// - @ZorphyState - a state / view-model type
/// - @ZorphyUnion - a closed set of variants
/// - @ZorphyIntent - a command with replay semantics
/// - @ZorphyValue - an immutable value with no identity
///
/// They carry no codegen toggles: every archetype generates the same
/// surface, and what varies is the semantics.
///
/// Usage:
/// ```dart
/// import 'package:zorphy_annotation/zorphy_annotation.dart';
///
/// @ZorphyEntity(principalKey: #id)
/// abstract class $User {
///   String get id;
///   String get name;
///   int get age;
/// }
/// ```
library;

// Export all annotations.
//
// The v3 archetype surface is the only class annotation API (issue #233
// removed the legacy `@Zorphy` / `@Zorphy2` / `ZorphyPreset` /
// `generate*` surface after the v3 migration gate).
// `zorphy.dart` already exports the core v3 surface (archetypes, archetype
// bases, the v3 patch contract and wire helpers, lenses, descriptors and the
// query types) — including `ZorphyField` and `ZorphyWireMode`, which used to
// be exported directly here, a duplicate path that drifted from the real
// surface (#1024, #1462). Re-exporting them again here was the cross-barrel
// leakage; they now resolve through the single documented barrel.
export 'zorphy.dart';
export 'src/intent.dart';
export 'src/wire_codec_table.dart';
export 'src/zorphy_query_predicates.dart';
