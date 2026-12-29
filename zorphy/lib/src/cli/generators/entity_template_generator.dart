import 'dart:io';

import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

import '../models/entity_config.dart';

part 'entity_template_generator/entity_template_spec_a.dart';
part 'entity_template_generator/entity_template_spec_b.dart';

/// The annotation package barrel — used when the consumer's `zuraffa_core`
/// does NOT re-export the zorro surface (below `8.0.0-dev.68`).
const String zorroAnnotationPackageUri =
    'package:zorphy_annotation/zorphy_annotation.dart';

/// The zuraffa_core umbrella barrel — from `8.0.0-dev.68` it re-exports the
/// zorro annotation surface (zuraffa_core#564), so it replaces the redundant
/// direct `zorro_annotation` import (arrrrny/zuraffa_codegen#2004).
const String zuraffaCoreBarrelUri = 'package:zuraffa_core/zuraffa_core.dart';

/// The first zuraffa_core release that re-exports the `zorphy_annotation`
/// surface from its umbrella barrel (zuraffa_core#564).
final Version zorroAnnotationReexportFrom = Version(8, 0, 0, pre: 'dev.68');

/// Whether [coreVersion]'s zuraffa_core umbrella re-exports the zorro
/// annotation surface, making an explicit annotation import redundant.
///
/// An absent (`null`) or unparsable target answers `false`: the import stays,
/// which is the shape that compiled before the re-export and cannot lose a
/// symbol. This mirrors zuraffa_codegen's `kernelReexportsZorphyAnnotation`.
bool zorroKernelReexportsAnnotation(String? coreVersion) {
  if (coreVersion == null) return false;
  final Version parsed;
  try {
    parsed = Version.parse(coreVersion.trim());
  } on FormatException {
    return false;
  }
  return parsed >= zorroAnnotationReexportFrom;
}

/// The barrel the zorro annotation surface is imported from and referenced by
/// for [coreVersion]: the zuraffa_core umbrella once it re-exports the zorro
/// surface (dev.68+), else the annotation package. Emitters resolve every
/// annotation reference and its import through this so the redundant
/// `package:zorphy_annotation/...` import cannot come back.
String zorroAnnotationSurfaceUri(String? coreVersion) =>
    zorroKernelReexportsAnnotation(coreVersion)
    ? zuraffaCoreBarrelUri
    : zorroAnnotationPackageUri;

/// The consumer's LOCKED `zuraffa_core` version, read from
/// [packageRoot]/`pubspec.lock`, or `null` when the lock is absent/unreadable
/// or names no `zuraffa_core`. An absent lock answers `null`, which the gate
/// treats as "unknown" and keeps the direct import — the degradation that
/// preserves the pre-reexport shape.
///
/// A pub workspace member keeps the single lock at the workspace root, so a
/// member without its own lock falls back to the owning workspace's lock; a
/// member lock that names `zuraffa_core` still wins. When no applicable lock
/// exists the answer is `null` and the direct import is kept.
String? lockedZuraffaCoreVersion(String packageRoot) {
  final own = _lockedVersionInLockDir(packageRoot);
  if (own != null) {
    return own;
  }
  // Pub workspaces keep one lock at the workspace root: walk up to the nearest
  // ancestor that declares a `workspace:` and read its lock.
  var dir = Directory(packageRoot);
  while (true) {
    final pubspec = File(p.join(dir.path, 'pubspec.yaml'));
    if (pubspec.existsSync() && _isWorkspaceRoot(pubspec)) {
      final fromWorkspace = _lockedVersionInLockDir(dir.path);
      if (fromWorkspace != null) {
        return fromWorkspace;
      }
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}

/// The `zuraffa_core` version [dir]/`pubspec.lock` pins, or `null` when the
/// lock is absent/unreadable or names no `zuraffa_core`.
String? _lockedVersionInLockDir(String dir) {
  final lock = File(p.join(dir, 'pubspec.lock'));
  if (!lock.existsSync()) return null;
  final Object? document;
  try {
    document = loadYaml(lock.readAsStringSync());
  } on Exception {
    return null;
  }
  if (document is! YamlMap) return null;
  final packages = document['packages'];
  if (packages is! YamlMap) return null;
  final entry = packages['zuraffa_core'];
  if (entry is! YamlMap) return null;
  final version = entry['version'];
  return version is String && version.trim().isNotEmpty ? version.trim() : null;
}

/// Whether [pubspec] declares a pub workspace root (`workspace:` key).
bool _isWorkspaceRoot(File pubspec) {
  final Object? document;
  try {
    document = loadYaml(pubspec.readAsStringSync());
  } on Exception {
    return false;
  }
  return document is YamlMap && document['workspace'] != null;
}

/// Generates entity template code.
///
/// Every Dart declaration is built as a `package:code_builder` spec and
/// formatted once (issue #368): no structural `StringBuffer` emission. The
/// only raw spans are the file header comment and preserved static-member
/// values, which code_builder cannot represent as typed nodes.
class EntityTemplateGenerator {
  const EntityTemplateGenerator._();

  /// Escapes a string value for safe interpolation into a Dart string
  /// literal. Handles apostrophes, backslashes, quotes, dollar signs, and
  /// line breaks. Mirrors `escapeDartStringLiteral` in json_generator.dart.
  ///
  /// Retained for callers that assemble a literal by hand (e.g. the
  /// field-insertion path in `entity_creator.dart`); the generator itself
  /// emits `@JsonKey` names through code_builder's own literal escaping.
  static String escapeDartStringLiteral(String value) {
    return value
        .replaceAll('\\', '\\\\') // backslash must be first
        .replaceAll("'", "\\'") // single quote
        .replaceAll('"', '\\"') // double quote
        .replaceAll('\$', '\\\$') // dollar sign
        .replaceAll('\n', '\\n') // newline
        .replaceAll('\r', '\\r') // carriage return
        .replaceAll('\t', '\\t'); // tab
  }

  /// Generate entity file content.
  /// Generates an entity host library, importing the zorro annotation surface
  /// from [coreVersion]'s zuraffa_core umbrella once it re-exports the zorro
  /// surface (dev.68+, arrrrny/zuraffa_codegen#2004) and deduping it against
  /// [imports] — the consumer's field-type imports — so the redundant
  /// `package:zorphy_annotation/zorphy_annotation.dart` import cannot appear.
  /// Below dev.68 (or with no resolved version) the direct annotation import
  /// is kept, the pre-reexport shape.
  static String generate(
    EntityConfig config,
    List<String> imports, {
    String? coreVersion,
  }) {
    return _emit([
      _EntityTemplateSpecsA._headerSpec(),
      ..._EntityTemplateSpecsA._annotationImports(imports, coreVersion),
      Directive.part(sharedPartUri(config)),
      _EntityTemplateSpecsA._classSpec(config),
      if (config.effectiveArchetype == ZorphyArchetype.union)
        ...config.variants.map(
          (variant) =>
              _EntityTemplateSpecsB._unionVariantClassSpec(config, variant),
        ),
    ]);
  }

  /// Generate subtype entity file content.
  static String generateSubtype(
    EntityConfig parentConfig,
    EntityConfig subtypeConfig,
    String parentClassName,
    bool isSealed,
    List<String> imports, {
    String? coreVersion,
  }) {
    return _emit([
      _EntityTemplateSpecsA._headerSpec(),
      ..._EntityTemplateSpecsA._annotationImports(imports, coreVersion),
      Directive.part(sharedPartUri(subtypeConfig)),
      _EntityTemplateSpecsA._subtypeClassSpec(
        subtypeConfig,
        parentConfig,
        parentClassName,
        isSealed,
      ),
    ]);
  }

  /// The `$Parent` reference for [root], with its type arguments appended when
  /// the root declares type parameters (issue #1503) — `implements $Box<T>`.
  /// Emitted as a symbol string via `refer`, the same mechanism the emitter
  /// already uses for generic field types, so this needs no separate
  /// type-argument node and leaves non-generic roots byte-identical.
  static String _genericRootRef(EntityConfig root) {
    final name = '\$${root.className}';
    if (root.typeParams.isEmpty) return name;
    return '$name<${root.typeParams.join(', ')}>';
  }

  /// Adds [config]'s type parameters to the class being built, in declaration
  /// order. No-op when the config declares none, so every default scaffold is
  /// byte-identical to the non-generic form (issue #1503).
  static void _addTypeParameters(ClassBuilder c, EntityConfig config) {
    if (config.typeParams.isEmpty) return;
    c.types.addAll([for (final tp in config.typeParams) Reference(tp)]);
  }

  /// Generate inline subtype (for sealed classes).
  static String generateInlineSubtype(
    String subtypeName,
    String parentClassName,
    bool parentIsSealed,
    List<FieldDefinition> fields,
    EntityConfig parentConfig,
  ) {
    final parentRef = _genericRootRef(parentConfig);
    return _emit([
      _EntityTemplateSpecsA._inlineSubtypeClassSpec(
        subtypeName,
        parentClassName,
        parentRef,
        fields,
        parentConfig,
      ),
    ]);
  }

  /// The `part` URI of the colocated generated file for [config]'s library
  /// (issue #309).
  ///
  /// The generated file is `<library>.zorphy.dart`, sitting BESIDE the source
  /// library it extends (`lib/a/b.dart` gets `lib/a/b.zorphy.dart`, and a
  /// library outside `lib/` gets `<name>.zorphy.dart` beside it at the same
  /// path). This restores the v2-lineage colocated convention: the v3
  /// `lib/_br_/` mirror tree (`<library>.part.dart` under a parallel `_br_/`
  /// directory) is retired — `_br_` is not a recognized community convention,
  /// a committed mirror tree skews from its generator, and the deep
  /// `part of '../../../src/...'` chains break on any directory move.
  ///
  /// Zorphy claims `.zorphy.dart` exclusively (arrrrny/zorphy#1019): it never
  /// emits `.g.dart`, so a library that also runs json_serializable /
  /// riverpod / freezed keeps `part '<library>.g.dart';` for those generators
  /// beside its Zorphy part.
  ///
  /// The path is fixed by the builder, NOT by this `part` directive:
  /// `zorphySharedPartBuilder` is a plain `build_to: source` output builder
  /// writing `<library>.zorphy.dart`. It deliberately does not use
  /// build_runner's `adds_to_library` / `BuildStep.librarySourceSink`, which
  /// forces the shared part under build_runner's reserved `_br_/` tree
  /// regardless of the consumer's directive. Changing a `part` directive
  /// alone therefore does not relocate the generated output.
  ///
  /// Because the generated file is colocated with the library, the `part` URI
  /// is always just the file name — it never embeds [EntityConfig.outputDir],
  /// so there is no directory walk, no `../` chain, and no path segment that
  /// could carry a quote into the single-quoted literal. The method stays a
  /// pure function of its inputs and never touches the filesystem.
  static String sharedPartUri(EntityConfig config) =>
      '${config.snakeName}.zorphy.dart';

  // --- emission helpers -----------------------------------------------------

  /// Formats [specs] as one Dart library, formatted once.
  static String emitLibrary(List<Spec> specs, {String? name}) {
    final library = Library((b) {
      if (name != null) b.name = name;
      b.body.addAll(specs);
    });
    final raw = library
        .accept(DartEmitter(useNullSafetySyntax: true))
        .toString();
    return DartFormatter(languageVersion: DartFormatter.latestLanguageVersion)
        .format(raw);
  }

  static String _emit(List<Spec> specs) => emitLibrary(specs);

  /// Emits [fields] as a code_builder-built class body for insertion into an
  /// existing source class. The temporary class is never written; only its
  /// formatted body is returned so user-owned source is not re-emitted.
  static String generateFieldInsertions(List<FieldDefinition> fields) {
    final source = _emit([
      Class((c) {
        c
          ..name = '_FieldInsertions'
          ..abstract = true;
        _EntityTemplateSpecsB._addFields(c, fields);
      }),
    ]);
    return fieldInsertionBody(source);
  }

  /// The body between the outermost braces of an emitted class [source].
  ///
  /// Exposed as a seam (#1026): the extraction is the behavior, so it is
  /// asserted directly instead of through a mutation-invisible guard.
  @visibleForTesting
  static String fieldInsertionBody(String source) {
    final match = RegExp(r'\{(.*)\}', dotAll: true).firstMatch(source);
    if (match == null) {
      throw StateError('code_builder did not emit a field-insertion class');
    }
    return match.group(1)!;
  }

  /// The components expression source for [index] — `#a`/`[#a, #b]` for a
  /// symbol index or `['a.b', 'c.d']` for a path index (issue #1456).
  /// Public so the `add-index` duplicate guard compares the same emission.
  static String indexComponentsSource(IndexDefinition index) =>
      index.paths != null
      ? _EntityTemplateSpecsA._indexPathsExpression(index.paths!)
      : _EntityTemplateSpecsA._indexComponentsExpression(index.fields);

  /// The `@ZorphyIndex(...)` annotation source for [index] — the symbol form
  /// `@ZorphyIndex([#a, #b], unique: true)` or the nested-path form
  /// `@ZorphyIndex(['a.b', 'c.d'])` (issue #1456, `zorphy add-index`).
  ///
  /// Returned unformatted (a `#symbol` argument is only valid in a constant
  /// annotation context, not standalone); the `add-index` caller splices it
  /// into the class and formats the whole file, exactly like the create path.
  static String generateIndexAnnotation(IndexDefinition index) {
    final isPath = index.paths != null;
    final components = isPath
        ? _EntityTemplateSpecsA._indexPathsExpression(index.paths!)
        : _EntityTemplateSpecsA._indexComponentsExpression(index.fields);
    final args = <String>[components];
    if (index.unique) args.add('unique: true');
    // Review of #1497, #15: a path index must use the named `.path`
    // constructor (the unnamed one expects symbol components and leaves
    // nestedPaths null → malformed, ZORPHY_E007). The unnamed constructor
    // stays for symbol indexes.
    final ctor = isPath ? 'ZorphyIndex.path' : 'ZorphyIndex';
    return '@$ctor(${args.join(', ')})';
  }

  /// The source of a single union variant class (`\$Name implements \$Union`,
  /// final fields + a const constructor), ready to append to the union
  /// library — the same emission `create --variant` uses inline (issue #1456,
  /// `zorphy add-variant`).
  static String generateUnionVariantSource(
    EntityConfig root,
    UnionVariantDefinition variant,
  ) {
    return _emit([_EntityTemplateSpecsB._unionVariantClassSpec(root, variant)])
        .trim();
  }

  /// The factory declaration source for [variant] on the union [root], matching
  /// the emission `create --variant` uses — a factory on the union named after
  /// the variant (lowercase), redirecting to the variant class, over the
  /// merged common+variant fields (issue #1456, `zorphy add-variant`). Built
  /// as source (a code_builder `Constructor` is not a standalone `Spec`) and
  /// formatted.
  static String generateUnionFactory(
    EntityConfig root,
    UnionVariantDefinition variant,
  ) {
    final fields = _EntityTemplateSpecsB._mergedVariantFields(root, variant);
    // Review of #1497, #16: type-before-name (`required String message`),
    // not the invalid name-before-type the old emitter produced; and an
    // empty merged set emits `()` rather than an empty named group.
    final params = fields
        .map((f) => '${f.nullable ? '' : 'required '}${f.fullType} ${f.name}')
        .join(', ');
    final paramGroup = fields.isEmpty ? '' : '{$params}';
    final source =
        'factory \$${root.className}.${variant.factoryName}'
        '($paramGroup) = \$${variant.className};';
    // Returned unformatted: a factory is class-member-only, so it cannot be
    // formatted standalone (the caller formats the merged file, where it
    // sits inside the union class and the formatter normalizes spacing).
    return source;
  }
}
