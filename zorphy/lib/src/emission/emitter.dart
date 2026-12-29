import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';
import 'package:pub_semver/pub_semver.dart';

/// Emits formatted Dart source from a [Library] spec.
///
/// This is the code_builder emission pipeline entry point.
/// Generators produce [Spec] objects; this class turns them into a
/// single formatted Dart library string.
class ZorphyEmitter {
  /// Default page width used by [DartFormatter].
  ///
  /// 80 follows the Dart style guide convention.
  /// Use [ZorphyEmitter.withPageWidth] to override.
  static const int defaultPageWidth = 80;

  /// Shared formatter reused by fragment-at-a-time emission.
  static final ZorphyEmitter shared = ZorphyEmitter();

  /// Page width configured for this emitter instance.
  final int pageWidth;

  /// Optional per-spec transform applied by [emitSpecs] before formatting —
  /// the composer's plugin seam (#1461): when set, every [Class] in the list
  /// is routed through the registry's typed hook and the list is re-emitted
  /// with the replacements. `null` (the default) emits the specs unchanged,
  /// so every existing caller is byte-identical.
  final List<Spec> Function(List<Spec> specs)? transformSpecs;

  /// The underlying formatter instance (created once, reused).
  final DartFormatter _formatter;

  /// Creates a new emitter with the default page width (80) and the default
  /// trailing-commas policy ([TrailingCommas.automate]) at the latest
  /// language version.
  ///
  /// [trailingCommas] and [languageVersion] let a caller pin the consumer's
  /// formatter policy (arrrrny/zorphy#1372): a fragment formatted with the
  /// consumer's `trailing_commas` is a fixed point of that consumer's own
  /// `dart format`, while the default keeps the historical automated output
  /// for every existing caller.
  ZorphyEmitter({
    int pageWidth = defaultPageWidth,
    TrailingCommas trailingCommas = TrailingCommas.automate,
    Version? languageVersion,
    this.transformSpecs,
  }) : pageWidth = pageWidth,
       _formatter = DartFormatter(
         languageVersion:
             languageVersion ?? DartFormatter.latestLanguageVersion,
         pageWidth: pageWidth,
         trailingCommas: trailingCommas,
       );

  /// Creates a new emitter with a custom page width.
  ///
  /// [trailingCommas] and [languageVersion] are optional and default to the
  /// automated policy and the latest language version, matching [ZorphyEmitter].
  ZorphyEmitter.withPageWidth(
    int width, {
    TrailingCommas trailingCommas = TrailingCommas.automate,
    Version? languageVersion,
    this.transformSpecs,
  }) : pageWidth = width,
       _formatter = DartFormatter(
         languageVersion:
             languageVersion ?? DartFormatter.latestLanguageVersion,
         pageWidth: width,
         trailingCommas: trailingCommas,
       );

  /// Emits the given [library] spec to a formatted Dart source string.
  ///
  /// When [strict] is `true` (used during validation), a
  /// [FormatterException] is propagated instead of falling back
  /// to raw output. This ensures that the spec pipeline's output
  /// can be compared byte-for-byte against the string pipeline.
  String emit(Library library, {bool strict = false}) {
    final raw = library.accept(DartEmitter()).toString();
    try {
      return _formatter.format(raw);
    } on FormatterException {
      if (strict) rethrow;
      // If formatting fails (e.g. the spec is a partial fragment),
      // return the raw output so the pipeline doesn't crash.
      return raw;
    }
  }

  /// Emits the given [library] spec with strict formatting.
  ///
  /// Convenience wrapper for [emit] with [strict] set to `true`.
  /// Used by the validation/comparison path in the orchestrator.
  String emitStrict(Library library) => emit(library, strict: true);

  /// Convenience: emits a list of [Spec] objects as a single library.
  ///
  /// If the list contains a [Library], that library is used directly.
  /// Otherwise, a new [Library] is created with the given specs as body.
  String emitSpecs(List<Spec> specs, {bool strict = false}) {
    if (specs.isEmpty) return '';

    // The composer's plugin seam (#1461): route the specs through the
    // registry transform before formatting. `null` (no registry) is the
    // identity, so every existing caller is byte-identical.
    final effective = transformSpecs?.call(specs) ?? specs;

    // If there's already a Library spec, use it.
    final existingLib = effective.whereType<Library>().toList();
    if (effective.length == 1 && existingLib.length == 1) {
      return emit(existingLib.first, strict: strict);
    }

    // Otherwise wrap in a new Library.
    final library = Library((b) {
      for (final spec in effective) {
        if (spec is Library) {
          // Merge its directives and body.
          for (final d in spec.directives) {
            b.directives.add(d);
          }
          for (final body in spec.body) {
            b.body.add(body);
          }
        } else {
          b.body.add(spec);
        }
      }
    });

    return emit(library, strict: strict);
  }
}
