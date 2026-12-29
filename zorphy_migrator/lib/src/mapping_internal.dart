part of 'mapping.dart';

/// Formats [specs] as one Dart library, formatted once.
String _emit(List<Spec> specs) {
  final library = Library((b) => b.body.addAll(specs));
  final raw = library.accept(DartEmitter(useNullSafetySyntax: true)).toString();
  return DartFormatter(languageVersion: DartFormatter.latestLanguageVersion)
      .format(raw);
}

/// Emits the doc comment and `@JsonKey(...)` / `@Default(...)` annotations
/// that a freezed field carries, on a getter or a concrete field.
///
/// Both the plain-class getter path and the concrete union-variant field
/// path go through this helper: a union variant is a real `final` field
/// (not a getter), but it must keep its wire name / default just like a
/// plain class field, otherwise a migrated `@JsonKey(name: 'x')` or
/// `@Default(y)` silently changes wire shape.
void _applyFieldAnnotations(
  List<String> docs,
  List<Expression> annotations,
  FreezedField field,
) {
  if (field.docComment != null) docs.add(field.docComment!);
  final jsonKeys = [...field.jsonKeyAnnotations];
  // freezed @Default(expr) → @JsonKey(defaultValue: expr): the archetype
  // keeps the field default as a constructor concern.
  if (field.defaultExpression != null) {
    final existing = jsonKeys.indexWhere((k) => k.startsWith('@JsonKey('));
    if (existing != -1) {
      jsonKeys[existing] = jsonKeys[existing].replaceFirst(
        '@JsonKey(',
        '@JsonKey(defaultValue: ${field.defaultExpression}, ',
      );
    } else {
      jsonKeys.add('@JsonKey(defaultValue: ${field.defaultExpression})');
    }
  }
  for (final jsonKey in jsonKeys) {
    annotations.add(_annotationExpression(jsonKey));
  }
}

/// A preserved source annotation (`@JsonKey(...)`) as a code_builder
/// annotation expression. The leading `@` is stripped — the emitter writes
/// it — and the rest is carried verbatim as a `Code` span.
Expression _annotationExpression(String annotation) {
  final body = annotation.startsWith('@')
      ? annotation.substring(1)
      : annotation;
  return CodeExpression(Code(body));
}

Method _getterSpec(FreezedField field, String type) {
  final docs = <String>[];
  final annotations = <Expression>[];
  _applyFieldAnnotations(docs, annotations, field);
  return Method((m) {
    m
      ..name = field.name
      ..type = MethodType.getter
      ..returns = refer(type)
      ..docs.addAll(docs)
      ..annotations.addAll(annotations);
  });
}

/// Emits a preserved static factory on the `$` class, re-pointing the
/// codegen `Name_` back to the generated concrete `Name`.
///
/// The signature is reconstructed as a typed code_builder [Method] (the
/// class body has no raw-code member); only the method BODY is carried as a
/// `Code` span, because it is an arbitrary preserved source fragment. The
/// source is captured from the start of its line (including the original
/// indentation and doc comment), so the re-pointing and re-parse keep its
/// documentation. Re-point `Name_` ONLY in identifier positions: string
/// literals and comments are preserved verbatim, so a factory body may
/// still legitimately mention the old name (a user-facing tag, a doc
/// reference) without corruption.
Method _parseStaticFactory(String methodSource, String name) {
  final oldName = '${name}_';
  // The source is captured from the start of its line (including the
  // original indentation), so no re-indent pass is needed here. Re-point
  // `Name_` ONLY in identifier positions: string literals and comments are
  // preserved verbatim, so a factory body may still legitimately mention
  // the old name (a user-facing tag, a doc reference) without corruption.
  final re = RegExp(
    r'''(["'])(?:\\.|(?!\1).)*\1|//[^\n]*|/\*[\s\S]*?\*/|\b''' +
        RegExp.escape(oldName) +
        r'''\b''',
  );
  final reindented = methodSource.replaceAllMapped(
    re,
    (m) => m.group(0) == oldName ? name : m.group(0)!,
  );

  // The doc comment travels with the preserved source (the detector
  // captures from the start of the member's line, including its `///`
  // lines). Pull those leading lines out so they ride on the reconstructed
  // method; the analyzer parse below sees the signature/body only.
  final docLines = <String>[];
  final bodyLines = <String>[];
  var seenSignature = false;
  for (final line in reindented.split('\n')) {
    final trimmed = line.trimLeft();
    if (!seenSignature && trimmed.startsWith('///')) {
      docLines.add(trimmed);
      continue;
    }
    seenSignature = true;
    bodyLines.add(line);
  }
  final signatureSource = bodyLines.join('\n');

  final wrapped = 'class __ZorphyFactoryHolder {\n$signatureSource\n}';
  final unit = parseString(content: wrapped, throwIfDiagnostics: false).unit;
  final holder = unit.declarations.whereType<ClassDeclaration>().first;
  final method = holder.body.childEntities.whereType<MethodDeclaration>().first;

  return Method((b) {
    b
      ..name = method.name.lexeme
      ..static = true
      ..returns = refer(method.returnType?.toSource() ?? 'void')
      ..docs.addAll(docLines);
    // A static getter (`static Foo_ get empty => Foo_();`) is admitted by the
    // detector's static+return-type guard; keep it a getter so `$Foo.empty`
    // stays a `Foo` rather than a function.
    if (method.isGetter) b.type = MethodType.getter;
    for (final t
        in method.typeParameters?.typeParameters ?? const <TypeParameter>[]) {
      b.types.add(refer(t.toSource()));
    }
    for (final a in method.metadata) {
      b.annotations.add(_annotationExpression(a.toSource()));
    }
    for (final p
        in method.parameters?.parameters ?? const <FormalParameter>[]) {
      final param = Parameter((pb) {
        pb.name = p.name?.lexeme ?? 'x';
        // `p.type` on a function-typed parameter (`int decode(String text)`)
        // is only the callback's return type; reconstruct the full function
        // type from its suffix so the preserved body still calls a function,
        // not an `int`.
        final suffix = p.functionTypedSuffix;
        String? typeSource;
        if (suffix != null) {
          final typeParams = suffix.typeParameters?.toSource() ?? '';
          final question = suffix.question != null ? '?' : '';
          typeSource =
              '${p.type?.toSource() ?? 'void'} Function'
              '$typeParams${suffix.formalParameters.toSource()}$question';
        } else {
          typeSource = p.type?.toSource();
        }
        if (typeSource != null) pb.type = refer(typeSource);
        for (final a in p.metadata) {
          pb.annotations.add(_annotationExpression(a.toSource()));
        }
        if (p is FieldFormalParameter) pb.toThis = true;
        if (p is SuperFormalParameter) pb.toSuper = true;
        final def = p.defaultClause?.value.toSource();
        if (def != null) pb.defaultTo = Code(def);
        if (p.isRequiredNamed) {
          pb.named = true;
          pb.required = true;
        } else if (p.isOptionalNamed) {
          pb.named = true;
        }
      });
      if (p.isRequiredPositional) {
        b.requiredParameters.add(param);
      } else {
        b.optionalParameters.add(param);
      }
    }
    final body = method.body;
    if (body is BlockFunctionBody) {
      b.body = Code(
        wrapped.substring(
          body.block.leftBracket.end,
          body.block.rightBracket.offset,
        ),
      );
    } else if (body is ExpressionFunctionBody) {
      b
        ..lambda = true
        ..body = Code(
          wrapped.substring(body.expression.offset, body.expression.end),
        );
    }
    if (body.isAsynchronous) {
      b.modifier = body.isGenerator
          ? MethodModifier.asyncStar
          : MethodModifier.async;
    }
  });
}

/// Renders an `@ExchangeableEnum()` class-based enum as a plain Dart
/// enum. Member names and declaration order (== the old wire order) are
/// preserved; doc comments are kept on the members.
Enum _exchangeableEnumSpec(FreezedClassModel model) {
  return Enum((e) {
    e.name = model.name;
    e.docs.addAll(_classDocs(model.docComment));
    for (var i = 0; i < model.enumMembers.length; i++) {
      final doc = model.enumMemberDocs.length > i
          ? model.enumMemberDocs[i]
          : null;
      e.values.add(
        EnumValue((v) {
          v.name = model.enumMembers[i];
          if (doc != null) v.docs.addAll(doc.split('\n'));
        }),
      );
    }
  });
}

/// Adds the class-level doc comment (sanitized to the working `///X` form)
/// to [builder]'s docs.
///
/// The zorphy generator (issue #88) leaks the content of doc-comment
/// lines written as `///- X` (or `/// X`) into the generated constructor —
/// the `- ` / space after `///` is consumed and the remaining token is
/// emitted as code, breaking the build. Normalize such lines to the
/// working `///X` form (content preserved, no space after the markers).
List<String> _classDocs(String? doc) =>
    doc == null ? const [] : _sanitizeDoc(doc).split('\n');

String _sanitizeDoc(String doc) =>
    doc.replaceAll('///- ', '///').replaceAll('/// ', '///');
