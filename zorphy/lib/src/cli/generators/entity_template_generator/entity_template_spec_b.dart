// Private spec-building helpers (group B) of entity_template_generator.dart.
//
// Part of entity_template_generator.dart; see the facade for the public
// entry points.
part of '../entity_template_generator.dart';

/// Static helper group B moved out of [EntityTemplateGenerator] to respect the
/// module LOC ceiling. The two public helpers (generateFieldInsertions,
/// fieldInsertionBody) stay on the facade class.
class _EntityTemplateSpecsB {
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
        ..implements.add(refer(EntityTemplateGenerator._genericRootRef(root)));
      EntityTemplateGenerator._addTypeParameters(c, root);
      for (final field in fields) {
        final annotations = <Expression>[
          if (field.jsonName != null)
            refer('ZorphyField').call([], {
              'wireName': CodeExpression(
                Code(
                  "'${EntityTemplateGenerator.escapeDartStringLiteral(field.jsonName!)}'",
                ),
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
          // Issue #1456: the full v3 field surface — one combined
          // `@ZorphyField(...)` for the wire flags plus the standalone
          // `@ZorphyRedacted()` / `@ZorphyDomainBool()` / `@ZorphyMock(...)`
          // annotations the create CLI now accepts in the field meta.
          m.annotations.addAll(_fieldAnnotations(field));
        }),
      );
    }
  }

  /// The annotations to emit on [field]'s getter: one combined
  /// `@ZorphyField(...)` carrying every set wire flag (wireName, ignore,
  /// includeIfNull, unknownEnumValue, includeInDigest), plus the standalone
  /// `@ZorphyRedacted()` / `@ZorphyDomainBool()` / `@ZorphyMock(...)` when the
  /// field declares them. Defaults emit nothing, so the pre-#1456 output for
  /// a plain field is byte-identical.
  static List<Expression> _fieldAnnotations(FieldDefinition field) {
    final annotations = <Expression>[];
    if (field.hasZorphyFieldFlags) {
      final args = <String, Expression>{};
      if (field.jsonName != null) {
        args['wireName'] = CodeExpression(
          Code(
            "'${EntityTemplateGenerator.escapeDartStringLiteral(field.jsonName!)}'",
          ),
        );
      }
      if (field.ignore) {
        args['ignore'] = literal(true);
      }
      if (field.includeIfNull != null) {
        args['includeIfNull'] = literal(field.includeIfNull!);
      }
      if (field.unknownEnumValue != null) {
        args['unknownEnumValue'] = refer(field.unknownEnumValue!);
      }
      if (field.includeInDigest != null) {
        args['includeInDigest'] = literal(field.includeInDigest!);
      }
      annotations.add(refer('ZorphyField').call([], args));
    }
    if (field.redacted) {
      annotations.add(refer('ZorphyRedacted').call([]));
    }
    if (field.domainBool) {
      annotations.add(refer('ZorphyDomainBool').call([]));
    }
    if (field.mockPreset != null || field.mockExample != null) {
      final args = <String, Expression>{};
      if (field.mockPreset != null) {
        args['preset'] = CodeExpression(
          Code(
            "'${EntityTemplateGenerator.escapeDartStringLiteral(field.mockPreset!)}'",
          ),
        );
      }
      if (field.mockExample != null) {
        args['example'] = refer(field.mockExample!);
      }
      annotations.add(refer('ZorphyMock').call([], args));
    }
    return annotations;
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
