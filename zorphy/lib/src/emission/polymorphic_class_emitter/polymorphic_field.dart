/// The resolved polymorphic field and its emitted type text.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

final class PolymorphicField {
  /// The field name.
  final String name;

  /// The declared type, `$`-prefixed class names included.
  final String type;

  /// Whether the field may be null.
  ///
  /// Faithful to the source `?`: drives `fromTrusted` requiredness and
  /// `copyWith`'s clear-to-null sentinel (see [_fromTrustedConstructor] and
  /// [_copyWith]). A nullable-bounded type parameter field stays nullable
  /// here even though its redundant `?` is suppressed in the emitted TYPE
  /// TEXT by [suppressQuestionMark].
  final bool isNullable;

  /// Whether hand-built IR explicitly suppresses the source `?`.
  ///
  /// Resolved fields leave this false so nullable generic constructor
  /// parameters remain type-safe (#351).
  final bool suppressQuestionMark;

  /// Whether the source carried `@ZorphyRedacted()` (zorphy#969).
  ///
  /// `toString()` prints a fixed `<redacted>` marker for such a field instead
  /// of interpolating its value; every other emitter ignores it.
  final bool isRedacted;

  /// The source field-formal default (`0`, `'unknown'`), or `null`.
  ///
  /// Carried from [ZorphyFieldIr.constructorDefault] so an emitted call that
  /// omits this field can supply the author's own default (#291).
  final String? constructorDefault;

  /// The leaf's own static-member names, when the resolver could read them.
  ///
  /// A forwarded default that names one of these (`static const defaultP`)
  /// would not resolve in the union factory's scope, so generation refuses it
  /// (#609). A bare identifier that is NOT among these — a library-level
  /// `const kDefault`, visible in the generated shared part — is allowed.
  final Set<String> staticMemberNames;

  const PolymorphicField({
    required this.name,
    required this.type,
    this.isNullable = false,
    this.suppressQuestionMark = false,
    this.isRedacted = false,
    this.constructorDefault,
    this.staticMemberNames = const {},
  });

  /// The type as emitted: the source `?` suffix applied exactly once.
  String get emittedType {
    if (!isNullable || suppressQuestionMark || type.endsWith('?')) return type;
    return '$type?';
  }
}

/// Emits the sealed roots and concrete leaves of one polymorphic hierarchy.
