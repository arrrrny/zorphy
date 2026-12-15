part of '../polymorphic_ir.dart';

enum ArchetypeKind {
  /// `@ZorphyEntity` — an aggregate/event root with its own identity.
  entity,

  /// `@ZorphyState` — a mutable/composed state node.
  state,

  /// `@ZorphyIntent` — a replay-safe command/intent envelope.
  intent,

  /// `@ZorphyValue` — an immutable value object with no identity.
  ///
  /// `@ZorphyUnion` lowers to this archetype: a union is a closed set of
  /// value variants, and it carries no principal key.
  value,
}

/// The compile-time diagnostics the parser reports (issue #177 §2).
///
/// Each code is a named, stable contract: the emitter layer maps it to an
/// `InvalidGenerationSourceError` and its message is built by
/// [ZorphyDiagnostic.render].
