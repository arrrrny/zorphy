import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:path/path.dart' as p;

import 'model.dart';

/// Locates freezed classes via RESOLVED AST analysis (no regex).
///
/// Detects `@freezed`, `@Freezed`, and `@unfreezed` by resolving each
/// annotation's constant value to `package:freezed_annotation`, so aliases
/// and prefixed imports are handled correctly.
class FreezedDetector {
  static const _freezedPkg = 'package:freezed_annotation';

  /// Analyzes [filePaths] (absolute) and returns detected freezed classes.
  ///
  /// [collection] lets the caller share one [AnalysisContextCollection] across
  /// detectors (the CLI passes a single collection for the whole run); when
  /// null a private collection is built as before.
  Future<List<FreezedClassModel>> detect(
    List<String> filePaths, {
    AnalysisContextCollection? collection,
  }) async {
    if (filePaths.isEmpty) return const [];

    final roots = <String>{for (final f in filePaths) p.dirname(f)}.toList();

    final effective =
        collection ??
        AnalysisContextCollection(
          includedPaths: roots,
          resourceProvider: PhysicalResourceProvider.INSTANCE,
        );

    final results = <FreezedClassModel>[];
    for (final file in filePaths) {
      final context = effective.contextFor(file);
      final unitResult = await context.currentSession.getResolvedUnit(file);
      if (unitResult is! ResolvedUnitResult) continue;
      results.addAll(_detectInUnit(unitResult));
    }
    return results;
  }

  List<FreezedClassModel> _detectInUnit(ResolvedUnitResult unit) {
    final found = <FreezedClassModel>[];
    for (final declaration in unit.unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      final kind = _freezedKind(declaration);
      if (kind == _FreezedKind.none) continue;
      found.add(_buildModel(declaration, kind, unit));
    }
    return found;
  }

  FreezedClassModel _buildModel(
    ClassDeclaration node,
    _FreezedKind kind,
    ResolvedUnitResult unit,
  ) {
    final filePath = unit.path;
    final LineInfo lineInfo = unit.lineInfo;
    final manual = <ManualItem>[];
    final name = node.namePart.typeName.lexeme;
    final typeParams =
        node.namePart.typeParameters?.typeParameters
            .map((t) => t.name.lexeme)
            .toList() ??
        const <String>[];

    final fields = <FreezedField>[];
    final variants = <UnionVariant>[];
    final bodyFields = <FreezedField>[];
    var hasFromJson = false;
    var hasToJson = false;

    final body = node.body;
    final members = body is BlockClassBody
        ? body.members
        : const <ClassMember>[];

    for (final member in members) {
      if (member is FieldDeclaration) {
        // Freezed v3 generative style: the data is declared as `final`
        // fields in the body (with the private empty `const Foo._();`
        // marker above), not in a factory. Read them as data fields.
        if (member.isStatic) continue;
        for (final variable in member.fields.variables) {
          if (variable.isConst) continue;
          final initializer = variable.initializer?.toSource();
          bodyFields.add(
            FreezedField(
              name: variable.name.lexeme,
              type: member.fields.type?.toSource() ?? 'dynamic',
              // No initializer -> the generative constructor supplies it, so
              // it is required; an initializer is the default value.
              isRequired: initializer == null,
              defaultExpression: initializer,
              docComment: variable.documentationComment?.tokens
                  .map((t) => t.lexeme)
                  .join('\n'),
            ),
          );
        }
        continue;
      }
      if (member is! ConstructorDeclaration) {
        if (member is MethodDeclaration) {
          manual.add(
            ManualItem(
              filePath: filePath,
              line: lineInfo.getLocation(member.offset).lineNumber,
              construct: '$name.${member.name.lexeme}',
              reason:
                  'custom ${member.isGetter ? 'getter' : 'method'} in class '
                  'body — never silently dropped, migrate by hand',
            ),
          );
        }
        continue;
      }

      if (member.factoryKeyword == null) {
        // The empty private generative marker `const Foo._();` is the v3
        // generative base, not a custom constructor — ignore it. Any other
        // non-factory constructor is custom and stays a manual item.
        if (_isIgnorableGenerativeCtor(member)) continue;
        manual.add(
          ManualItem(
            filePath: filePath,
            line: lineInfo.getLocation(member.offset).lineNumber,
            construct: '$name.${member.name?.lexeme ?? '(unnamed)'}',
            reason: 'non-factory constructor — migrate by hand',
          ),
        );
        continue;
      }

      final factoryName = member.name?.lexeme;

      // fromJson detection: factory Foo.fromJson(...) => _$FooFromJson(...)
      if (factoryName == 'fromJson') {
        hasFromJson = true;
        continue;
      }

      final redirect = member.redirectedConstructor;
      final redirectTypeName = redirect?.type.name.lexeme;
      if (redirect == null) {
        // A factory with a body and no redirect is a custom
        // non-redirecting factory: its parameters must not be merged into
        // the data fields and its body must not be dropped silently.
        manual.add(
          ManualItem(
            filePath: filePath,
            line: lineInfo.getLocation(member.offset).lineNumber,
            construct: '$name.${factoryName ?? '(unnamed)'}',
            reason:
                'non-redirecting custom factory with a body — migrate by hand',
          ),
        );
        continue;
      }

      final isUnionVariant = redirectTypeName != '_$name';

      final params = _readParams(member, filePath, lineInfo, manual);

      if (isUnionVariant) {
        variants.add(
          UnionVariant(
            className: redirectTypeName!,
            factoryName: factoryName,
            fields: params,
          ),
        );
      } else {
        // Core `= _Foo;` factory — the data fields.
        fields.addAll(params);
      }
    }

    // v3 generative classes carry their data as body `final` fields and no
    // primary factory; classic classes carry it in the primary factory.
    // Merge any body fields not already part of the data (deduped by name)
    // so a hybrid class is not silently lossy either.
    if (fields.isEmpty && bodyFields.isNotEmpty) {
      fields.addAll(bodyFields);
    } else {
      for (final bodyField in bodyFields) {
        if (!fields.any((f) => f.name == bodyField.name)) {
          fields.add(bodyField);
        }
      }
    }

    // Class-level @Assert / @JsonConverter cannot be expressed on the emitted
    // archetype — a manual item, never silently dropped.
    for (final meta in node.metadata) {
      final identity = _annotationIdentity(meta.elementAnnotation);
      if (identity == null) continue;
      if (_isAssertOrJsonConverter(identity.typeName, identity.uri)) {
        manual.add(
          ManualItem(
            filePath: filePath,
            line: lineInfo.getLocation(node.offset).lineNumber,
            construct: name,
            reason: '@${identity.typeName} on the class — migrate by hand',
          ),
        );
      }
    }

    // @Freezed(toJson: true) style options
    for (final meta in node.metadata) {
      final obj = meta.elementAnnotation?.computeConstantValue();
      if (obj == null) continue;
      if (obj.getField('toJson')?.toBoolValue() == true) hasToJson = true;
    }

    if (kind == _FreezedKind.unfreezed) {
      manual.add(
        ManualItem(
          filePath: filePath,
          line: lineInfo.getLocation(node.offset).lineNumber,
          construct: name,
          reason:
              '@unfreezed mutable model — zorphy is immutable-first; '
              'migrate by hand',
        ),
      );
    }

    final doc = node.documentationComment?.tokens
        .map((t) => t.lexeme)
        .join('\n');

    return FreezedClassModel(
      name: name,
      filePath: filePath,
      typeParameters: typeParams,
      fields: fields,
      variants: variants,
      hasFromJson: hasFromJson,
      hasToJson: hasToJson,
      isUnfreezed: kind == _FreezedKind.unfreezed,
      manualItems: manual,
      spanStart: node.offset,
      spanEnd: node.end,
      docComment: doc,
    );
  }

  /// The annotation's `(typeName, uri)`, preferring the computed constant
  /// value but falling back to the annotation element — a generic annotation
  /// (e.g. `@JsonConverter<String, int>`) may not compute a constant value,
  /// and its identity is still needed to flag it as manual.
  ({String? typeName, String? uri})? _annotationIdentity(
    ElementAnnotation? annotation,
  ) {
    if (annotation == null) return null;
    final obj = annotation.computeConstantValue();
    final type = obj?.type;
    // Use the type's ELEMENT (the annotation class), not the display string,
    // so generic annotations (`@JsonConverter<String, int>`) still yield the
    // bare class name `JsonConverter` and the right library.
    final element =
        type?.element ??
        (annotation.element is ClassElement ? annotation.element : null);
    if (element == null) return null;
    return (
      typeName: element.name,
      uri: element.library?.firstFragment.source.uri.toString(),
    );
  }

  /// Whether [typeName]/[uri] is `@Assert` or `@JsonConverter` from the
  /// annotation libraries — neither can be expressed on the emitted v3
  /// archetype, so both become manual items (never silently dropped).
  bool _isAssertOrJsonConverter(String? typeName, String? uri) {
    if (typeName != 'Assert' && typeName != 'JsonConverter') return false;
    return (uri?.startsWith(_freezedPkg) ?? false) ||
        (uri?.startsWith('package:json_annotation') ?? false);
  }

  /// The empty private generative marker `const Foo._();`: a non-factory,
  /// private (`_`), parameterless constructor with an empty body. It is the
  /// v3 generative base, not custom logic — ignore it, do not flag it and
  /// do not read it as data.
  bool _isIgnorableGenerativeCtor(ConstructorDeclaration member) {
    if (member.factoryKeyword != null) return false;
    if (member.name?.lexeme != '_') return false;
    if (member.parameters.parameters.isNotEmpty) return false;
    final body = member.body;
    if (body is BlockFunctionBody) return body.block.statements.isEmpty;
    return true;
  }

  List<FreezedField> _readParams(
    ConstructorDeclaration member,
    String filePath,
    LineInfo lineInfo,
    List<ManualItem> manual,
  ) {
    final fields = <FreezedField>[];
    for (final param in member.parameters.parameters) {
      final paramName = param.name?.lexeme;
      if (paramName == null) continue;

      final element = param.declaredFragment?.element;
      final type = element != null
          ? element.type.getDisplayString()
          : 'dynamic';

      final isNamedParam = param.isRequiredNamed || param.isOptionalNamed;

      String? defaultExpr;
      final jsonKeys = <String>[];

      for (final meta in param.metadata) {
        final identity = _annotationIdentity(meta.elementAnnotation);
        if (identity == null) continue;
        final src = meta.toSource();
        if (_isAssertOrJsonConverter(identity.typeName, identity.uri)) {
          // @Assert / @JsonConverter on a field cannot be expressed on the
          // emitted archetype — a manual item, never silently dropped.
          manual.add(
            ManualItem(
              filePath: filePath,
              line: lineInfo.getLocation(param.offset).lineNumber,
              construct: paramName,
              reason: '@${identity.typeName} on field — migrate by hand',
            ),
          );
          continue;
        }
        if (identity.typeName == 'Default' &&
            (identity.uri?.startsWith(_freezedPkg) ?? false)) {
          defaultExpr =
              RegExp(
                r'^@Default\((.*)\)$',
                dotAll: true,
              ).firstMatch(src)?.group(1) ??
              src;
        } else if (identity.typeName == 'JsonKey') {
          jsonKeys.add(src);
        }
      }

      // Word-boundary self-reference check: the old `contains` matched the
      // field name inside unrelated identifiers (`a` inside `false`), and
      // would spuriously manual-item a valid default.
      if (defaultExpr != null &&
          RegExp(r'\b' + RegExp.escape(paramName) + r'\b')
              .hasMatch(defaultExpr)) {
        manual.add(
          ManualItem(
            filePath: filePath,
            line: lineInfo.getLocation(param.offset).lineNumber,
            construct: paramName,
            reason:
                '@Default expression references its own field — '
                'migrate by hand',
          ),
        );
      }

      fields.add(
        FreezedField(
          name: paramName,
          type: type,
          isRequired: param.isRequired,
          defaultExpression: defaultExpr,
          jsonKeyAnnotations: jsonKeys,
          isNamedParam: isNamedParam,
        ),
      );
    }
    return fields;
  }

  _FreezedKind _freezedKind(ClassDeclaration node) {
    var result = _FreezedKind.none;
    for (final meta in node.metadata) {
      final obj = meta.elementAnnotation?.computeConstantValue();
      if (obj == null) continue;
      final uri = obj.type?.element?.library?.firstFragment.source.uri
          .toString();
      if (uri == null || !uri.startsWith(_freezedPkg)) continue;
      final typeName = obj.type?.getDisplayString();
      if (typeName == 'Unfreezed') return _FreezedKind.unfreezed;
      if (typeName == 'Freezed') {
        // `@unfreezed` is `const Freezed(equal: false, ...)` in
        // freezed_annotation 3.x — distinguish via the `equal` field.
        if (obj.getField('equal')?.toBoolValue() == false) {
          return _FreezedKind.unfreezed;
        }
        result = _FreezedKind.freezed;
      }
    }
    return result;
  }
}

enum _FreezedKind { none, freezed, unfreezed }
