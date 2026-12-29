import 'dart:io';

import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

import '../models/entity_config.dart';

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
      _headerSpec(),
      ..._annotationImports(imports, coreVersion),
      Directive.part(sharedPartUri(config)),
      _classSpec(config),
      if (config.effectiveArchetype == ZorphyArchetype.union)
        ...config.variants.map(
          (variant) => _unionVariantClassSpec(config, variant),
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
      _headerSpec(),
      ..._annotationImports(imports, coreVersion),
      Directive.part(sharedPartUri(subtypeConfig)),
      _subtypeClassSpec(subtypeConfig, parentConfig, parentClassName, isSealed),
    ]);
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
      _inlineSubtypeClassSpec(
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

  /// The auto-generated header comment. A `Code` span (not a declaration),
  /// with a trailing newline so the following directive starts on its own
  /// line.
  static Spec _headerSpec() => Code('// Auto-generated by Zorphy\n');

  /// The host's import directives: the annotation surface for [coreVersion]
  /// first, then [imports] deduplicated against it and sorted.
  ///
  /// From zuraffa_core dev.68 the surface is the umbrella barrel, which the
  /// field-type imports usually already carry — so the direct
  /// `package:zorphy_annotation/zorphy_annotation.dart` import is dropped and
  /// the umbrella is emitted once (issue #1418). Below dev.68 the annotation
  /// package is the surface and the imports are unchanged.
  static List<Spec> _annotationImports(
    List<String> imports,
    String? coreVersion,
  ) {
    final annotationUri = zorroAnnotationSurfaceUri(coreVersion);
    final rest = <String>[];
    final seen = <String>{annotationUri};
    for (final i in imports) {
      final uri = _importUriOf(i);
      if (uri == null) {
        // Not a plain import (conditional / re-quoted URI): preserve verbatim.
        rest.add(i);
        continue;
      }
      if (seen.contains(uri)) {
        continue; // dedupe plain imports, incl. the surface
      }
      seen.add(uri);
      rest.add(i);
    }
    rest.sort();
    // The annotation surface is a bare package URI; the consumer imports are
    // full `import '...'` strings, so they go through different emitters.
    return [Directive.import(annotationUri), ...rest.map(_importSpec)];
  }

  /// The URI a consumer import string refers to: the URI inside a full
  /// `import '...';` directive, or a bare package URI, or `null` when the
  /// string is not a plain import (preserved verbatim elsewhere).
  /// A full `import '...';` / `import "...";` directive — single or double
  /// quoted. The quote style must not matter for deduplication: a
  /// double-quoted umbrella import has to match the surface URI, or it
  /// survives the filter and the umbrella is emitted twice.
  static String? _importUriOf(String import) {
    final full = RegExp(r"""^\s*import\s+['"]([^'"]+)['"]\s*;?\s*$""")
        .firstMatch(import.trim());
    if (full != null) {
      return full.group(1);
    }
    // A bare URI, single- or double-quoted, or unquoted.
    final bare = RegExp(r"""^(?:['"]([^'"]+)['"]|([^'"\s]+))$""")
        .firstMatch(import.trim());
    return bare?.group(1) ?? bare?.group(2);
  }

  static Spec _importSpec(String import) {
    final match = RegExp(r"""^\s*import\s+(?:'([^']*)'|"([^"']*)")\s*;?\s*$""")
        .firstMatch(import);
    final uri = match?.group(1) ?? match?.group(2);
    if (uri != null) return Directive.import(uri);
    return Code('$import\n');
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

  static Class _classSpec(EntityConfig config) {
    return Class((c) {
      c
        ..name = _abstractClassName(config)
        ..abstract = true
        ..docs.add('/// ${config.className} entity')
        ..annotations.addAll(_annotationSpecs(config));
      _addTypeParameters(c, config);
      if (config.extendsInterface != null) {
        c.implements.add(
          refer(_normalizeExtendsInterface(config.extendsInterface!)),
        );
      }
      _addFields(
        c,
        config.fields,
        prependAutoId: _ownsIdentity(config),
        principalKeys: config.principalKeyFields,
        indexFields: config.effectiveArchetype == ZorphyArchetype.entity
            ? [for (final index in config.indexes) ...index.fields]
            : const [],
      );
      if (config.effectiveArchetype == ZorphyArchetype.union) {
        _addUnionVariantFactories(c, config);
      }
      _addStatics(c, config.staticMembers);
    });
  }

  static Class _subtypeClassSpec(
    EntityConfig subtypeConfig,
    EntityConfig parentConfig,
    String parentClassName,
    bool parentIsSealed,
  ) {
    final parentRef = _genericRootRef(parentConfig);
    return Class((c) {
      c
        ..name = '\$${subtypeConfig.className}'
        ..abstract = true
        ..docs.add(
          '/// ${subtypeConfig.className} entity (subtype of $parentClassName)',
        )
        ..annotations.add(_subtypeArchetypeAnnotation(parentConfig))
        ..implements.add(refer(parentRef));
      _addTypeParameters(c, parentConfig);
      _addFields(c, subtypeConfig.fields);
    });
  }

  /// The subtype's archetype mirrors the PARENT's (issue #1455): a union
  /// parent keeps variants as `@ZorphyValue()`, while an entity/state/intent
  /// parent gives the subtype that archetype WITHOUT a principalKey of its own
  /// (it inherits the root identity). Hardcoding `@ZorphyValue()` here broke
  /// mixed-archetype builds (ZORPHY_E002).
  static Expression _subtypeArchetypeAnnotation(EntityConfig parentConfig) {
    switch (parentConfig.effectiveArchetype) {
      case ZorphyArchetype.union:
        return refer('ZorphyValue').call([]);
      case ZorphyArchetype.entity:
        // No principalKey — inherited from the root (issue #1455).
        return refer('ZorphyEntity').call([]);
      case ZorphyArchetype.state:
        return refer('ZorphyState').call([]);
      case ZorphyArchetype.intent:
        return refer(
          'ZorphyIntent',
        ).call([], {'replaySafe': literal(parentConfig.replaySafe ?? false)});
      case ZorphyArchetype.value:
        return refer('ZorphyValue').call([]);
    }
  }

  static Class _inlineSubtypeClassSpec(
    String subtypeName,
    String parentClassName,
    String parentRef,
    List<FieldDefinition> fields,
    EntityConfig parentConfig,
  ) {
    return Class((c) {
      c
        ..name = '\$$subtypeName'
        ..abstract = true
        ..docs.add('/// $subtypeName entity (subtype of $parentClassName)')
        ..annotations.add(_subtypeArchetypeAnnotation(parentConfig))
        ..implements.add(refer(parentRef));
      _addTypeParameters(c, parentConfig);
      if (fields.isNotEmpty) _addFields(c, fields);
    });
  }

  /// The source abstract class name a scaffold declares. V3 unions use the
  /// same single-`$` source convention as every other archetype.
  static String _abstractClassName(EntityConfig config) =>
      '\$${config.className}';

  /// The class annotations for [config]: the archetype, then one
  /// `@ZorphyIndex` per declared index (issue #996).
  static List<Expression> _annotationSpecs(EntityConfig config) => [
    _annotationSpec(config),
    if (config.effectiveArchetype == ZorphyArchetype.entity)
      for (final index in config.indexes)
        refer('ZorphyIndex').call(
          [CodeExpression(Code(_indexComponentsExpression(index.fields)))],
          {if (index.unique) 'unique': literal(true)},
        ),
  ];

  /// The `@ZorphyIndex(...)` component argument: `#price` for one field,
  /// `[#sellerId, #sku]` for an ordered composite (issue #996).
  static String _indexComponentsExpression(List<String> fields) {
    if (fields.length == 1) return '#${fields.single}';
    return '[${fields.map((field) => '#$field').join(', ')}]';
  }

  /// Builds the v3 archetype annotation for [config].
  ///
  /// The v3 surface is zero-toggle (issue #233): a sealed class is a
  /// `@ZorphyUnion`, an entity with its own identity is an
  /// `@ZorphyEntity(principalKey: #id)`, and everything else is a
  /// `@ZorphyValue`. The legacy `generate*` / `kind` / `autoId` / `typeKey`
  /// toggles are gone.
  static Expression _annotationSpec(EntityConfig config) {
    final explicitSubTypes = config.explicitSubtypes;
    switch (config.effectiveArchetype) {
      case ZorphyArchetype.entity:
        // A class with --extends is a subtype: it inherits the root's
        // principalKey instead of declaring its own (issue #1455).
        final args = <String, Expression>{
          if (config.extendsInterface == null)
            'principalKey': CodeExpression(
              Code(_principalKeyExpression(config)),
            ),
          if (explicitSubTypes.isNotEmpty)
            'explicitSubTypes': CodeExpression(
              Code(_explicitSubTypesArg(explicitSubTypes)),
            ),
        };
        return refer('ZorphyEntity').call([], args);
      case ZorphyArchetype.value:
        return refer('ZorphyValue').call([]);
      case ZorphyArchetype.union:
        return refer('ZorphyUnion').call([]);
      case ZorphyArchetype.state:
        return refer('ZorphyState').call([], {
          if (explicitSubTypes.isNotEmpty)
            'explicitSubTypes': CodeExpression(
              Code(_explicitSubTypesArg(explicitSubTypes)),
            ),
        });
      case ZorphyArchetype.intent:
        if (config.replaySafe == null) {
          throw ArgumentError('Intent scaffolds require replaySafe.');
        }
        return refer('ZorphyIntent').call([], {
          'replaySafe': literal(config.replaySafe!),
          if (explicitSubTypes.isNotEmpty)
            'explicitSubTypes': CodeExpression(
              Code(_explicitSubTypesArg(explicitSubTypes)),
            ),
        });
    }
  }

  /// The `explicitSubTypes:` argument source for [subtypes] — the subtype
  /// source classes `[$A, $B]` (issue #1455). A `Name:wire` spec contributes
  /// its name; a leading `$` is normalized away.
  static String _explicitSubTypesArg(List<String> subtypes) =>
      '[${subtypes.map((s) => '\$${s.split(':').first.replaceAll(RegExp(r'^\$+'), '')}').join(', ')}]';

  /// The `principalKey:` argument's source for [config] — `#id` for a scalar
  /// identity, `[#sellerId, #sku]` for a composite one, in the declared order
  /// (issue #843).
  static String _principalKeyExpression(EntityConfig config) {
    final keyFields = config.principalKeyFields;
    if (keyFields.length == 1) return '#${keyFields.single}';
    return '[${keyFields.map((key) => '#$key').join(', ')}]';
  }

  /// Whether this scaffold is a root `@ZorphyEntity`, whose annotation
  /// promises `principalKey: #id` (issue #297).
  ///
  /// Identity is not a toggle: the field is declared even when the
  /// caller listed none, because the v3 diagnostics (`ZORPHY_E001`)
  /// reject a key that names no field. A class implementing another
  /// interface inherits its identity instead, so an inherited getter is
  /// never redeclared.
  static bool _ownsIdentity(EntityConfig config) =>
      config.effectiveArchetype == ZorphyArchetype.entity &&
      config.extendsInterface == null;

  /// Normalize the extends interface name to use the `$`-prefixed source
  /// abstract class name.
  ///
  /// - `AuthenticationResult` → `\$AuthenticationResult`
  /// - `\$AuthenticationResult` → `\$AuthenticationResult` (no change)
  /// - `\$\$Shape` → `\$\$Shape` (no change, sealed class)
  ///
  /// This ensures the analyzer can resolve the implements target at
  /// source-analysis time (the source abstract class exists; the generated
  /// concrete class does not).
  static String _normalizeExtendsInterface(String name) {
    if (name.startsWith(r'$')) return name;
    return '\$$name';
  }

  static void _addUnionVariantFactories(
    ClassBuilder root,
    EntityConfig config,
  ) {
    for (final variant in config.variants) {
      final fields = _mergedVariantFields(config, variant);
      root.constructors.add(
        Constructor((constructor) {
          constructor
            ..name = variant.factoryName
            ..factory = true
            ..redirect = refer('\$${variant.className}');
          for (final field in fields) {
            constructor.optionalParameters.add(
              Parameter(
                (parameter) => parameter
                  ..name = field.name
                  ..named = true
                  ..required = !field.nullable
                  ..type = refer(field.fullType),
              ),
            );
          }
        }),
      );
    }
  }

  /// The fields a concrete variant class must declare: the union's common root
  /// fields merged with the variant's own fields.
  ///
  /// A concrete variant `implements $Result`, so it must implement every getter
  /// the abstract root declares — an empty variant of a union with a common
  /// `requestId` field otherwise fails analysis with a missing implementation.
  /// A variant field whose name matches a common field wins (the variant is
  /// the more specific declaration); the common field is dropped in that case.
  static List<FieldDefinition> _mergedVariantFields(
    EntityConfig root,
    UnionVariantDefinition variant,
  ) {
    final variantNames = {for (final field in variant.fields) field.name};
    return [
      for (final field in root.fields)
        if (!variantNames.contains(field.name)) field,
      ...variant.fields,
    ];
  }

  static Class _unionVariantClassSpec(
    EntityConfig root,
    UnionVariantDefinition variant,
  ) {
    final fields = _mergedVariantFields(root, variant);
    return Class((c) {
      c
        ..name = '\$${variant.className}'
        ..docs.add('/// ${variant.className} variant of ${root.className}')
        ..annotations.add(refer('ZorphyValue').call([]))
        ..implements.add(refer(_genericRootRef(root)));
      _addTypeParameters(c, root);
      for (final field in fields) {
        final annotations = <Expression>[
          if (field.jsonName != null)
            refer('ZorphyField').call([], {
              'wireName': CodeExpression(
                Code("'${escapeDartStringLiteral(field.jsonName!)}'"),
              ),
            }),
        ];
        c.fields.add(
          Field(
            (f) => f
              ..name = field.name
              ..modifier = FieldModifier.final$
              ..type = refer(field.fullType)
              ..annotations.addAll(annotations),
          ),
        );
      }
      c.constructors.add(
        Constructor((constructor) {
          constructor.constant = true;
          for (final field in fields) {
            constructor.optionalParameters.add(
              Parameter(
                (parameter) => parameter
                  ..name = field.name
                  ..named = true
                  ..required = !field.nullable
                  ..toThis = true,
              ),
            );
          }
        }),
      );
    });
  }

  /// Adds the getter declarations for [fields], emitting a
  /// `@ZorphyField(wireName: ...)` annotation above a getter when the field's
  /// [FieldDefinition.jsonName] differs from its Dart [FieldDefinition.name].
  ///
  /// The annotation is zorphy's own (zorphy_annotation): layer 0 no longer
  /// re-exports `@JsonKey` since 3.9.0 (#1027), so a scaffold that emitted it
  /// would not analyze without an extra `json_annotation` dependency.
  ///
  /// When [prependAutoId] is true and no field is named `id`, the
  /// `String get id;` identity field is written first.
  static void _addFields(
    ClassBuilder c,
    List<FieldDefinition> fields, {
    bool prependAutoId = false,
    List<String> principalKeys = const [],
    List<String> indexFields = const [],
  }) {
    // EVERY missing component is declared, not just a scalar `id`: the resolver
    // rejects a key component that names no field (ZORPHY_E001), so a composite
    // scaffold must declare all of them (issue #843).
    if (prependAutoId) {
      for (final principalKey in principalKeys) {
        if (fields.any((f) => f.name == principalKey)) continue;
        c.methods.add(
          Method(
            (m) => m
              ..name = principalKey
              ..type = MethodType.getter
              ..returns = refer('String'),
          ),
        );
      }
    }
    // An index component is an emitted field name too: declare every missing
    // one as `String`, exactly like a principal-key component, so the
    // scaffold's `@ZorphyIndex` never names an undeclared field (issue #996).
    for (final indexed in indexFields) {
      if (fields.any((f) => f.name == indexed)) continue;
      if (c.methods.build().any((m) => m.name == indexed)) continue;
      c.methods.add(
        Method(
          (m) => m
            ..name = indexed
            ..type = MethodType.getter
            ..returns = refer('String'),
        ),
      );
    }
    for (final field in fields) {
      c.methods.add(
        Method((m) {
          m
            ..name = field.name
            ..type = MethodType.getter
            ..returns = refer(field.fullType);
          if (field.jsonName != null) {
            m.annotations.add(
              refer('ZorphyField').call([], {
                'wireName': CodeExpression(
                  Code("'${escapeDartStringLiteral(field.jsonName!)}'"),
                ),
              }),
            );
          }
        }),
      );
    }
  }

  /// Emits [fields] as a code_builder-built class body for insertion into an
  /// existing source class. The temporary class is never written; only its
  /// formatted body is returned so user-owned source is not re-emitted.
  static String generateFieldInsertions(List<FieldDefinition> fields) {
    final source = _emit([
      Class((c) {
        c
          ..name = '_FieldInsertions'
          ..abstract = true;
        _addFields(c, fields);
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

  /// Emits static final class members in "name:type:value" format.
  static void _addStatics(ClassBuilder c, List<String> staticMembers) {
    for (final entry in staticMembers) {
      final parts = entry.split(':');
      if (parts.length < 3) continue;
      final name = parts[0].trim();
      final type = parts[1].trim();
      final value = parts.sublist(2).join(':').trim();
      c.fields.add(
        Field(
          (f) => f
            ..name = name
            ..static = true
            ..modifier = FieldModifier.final$
            ..type = refer(type)
            ..assignment = Code(value),
        ),
      );
    }
  }
}
