part of '../polymorphic_ir.dart';

final class ZorphyVariantFactoryIr {
  /// The factory's name on the root (`network`), without the class prefix.
  final String name;

  /// The variant class the factory redirects to, prefixes included
  /// (`$NetworkFailure`) — the emitter lowers it the same way every other
  /// `$`-prefixed name is lowered.
  final String variantClassName;

  /// The variant target's qualified identity (`libraryUri#ClassName`), or
  /// empty for a hand-built IR. Two libraries may declare the same
  /// `$NetworkFailure`; the emitter matches this identity before falling back
  /// to [variantClassName] so a factory never reads a same-named foreign
  /// variant's fields (arrrrny/zorphy#1447).
  final String variantQualifiedName;

  /// The factory's parameters EXACTLY as the source declared them (names,
  /// requiredness, defaults), or `const []` when the IR was built without the
  /// analyzer element.
  ///
  /// The declaration is the contract: `bool isRetryable = false` on the source
  /// factory must stay optional on the generated one, instead of being
  /// re-derived from the variant's fields where every non-nullable field
  /// becomes `required` (#290). The emitter falls back to the field-derived
  /// list only when declaration metadata is UNAVAILABLE — see
  /// [hasDeclaredParameters].
  final List<ZorphyUserParamIr> parameters;

  /// Whether [parameters] came from a real source declaration.
  ///
  /// `[]` is ambiguous: it is both an explicitly empty declaration
  /// (`factory $State.idle() = $Idle`) and the "no analyzer element" sentinel
  /// used by hand-built IR. Conflating the two made the emitter generate
  /// `idle({required int count})` for an author who wrote `idle()` (#291).
  /// The parser sets this to `true`; hand-built IR leaves it `false` and keeps
  /// the field-derived fallback.
  final bool hasDeclaredParameters;

  const ZorphyVariantFactoryIr({
    required this.name,
    required this.variantClassName,
    this.variantQualifiedName = '',
    this.parameters = const [],
    this.hasDeclaredParameters = false,
  });

  @override
  String toString() => '$name = $variantClassName';
}

/// One user-declared member a `@ZorphyUnion` root carries onto its generated
/// sealed class (issue #271): a `static` method or a body `factory`
/// constructor.
///
/// The SIGNATURE is structured data read from the analyzer element (lossless),
/// so the emitter rebuilds it as a `code_builder` [Method]/[Constructor]. The
/// BODY cannot be rebuilt from the AST without loss, so its ORIGINAL source
/// text is carried in [bodySource] and spliced through a `code_builder` `Code`
/// after the emitter rewrites `$Variant` identifiers to `Variant`.
