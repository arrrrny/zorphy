part of 'mapping.dart';

/// Factory rendering for [ZorphyRenderer] — the preserved static-factory
/// re-point and the `@JsonKey` annotation expression — split out of
/// `mapping.dart` under the #1581 LOC ceiling (issue #1581). Pure
/// relocation: identical bodies and behaviour, private extension, no
/// public API change.
extension _ZorphyRendererFactories on ZorphyRenderer {
  Expression _annotationExpression(String annotation) {
    final body = annotation.startsWith('@')
        ? annotation.substring(1)
        : annotation;
    return CodeExpression(Code(body));
  }

  Method? _parseStaticFactory(String methodSource, String name) {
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
    // #1588: an empty/malformed static factory must not throw `StateError`
    // from an unchecked `.first`. Check the holder and the method list before
    // touching `.first`, skip the factory, and record a structured diagnostic
    // in [warnings] instead so the migration reports it and carries on.
    final holders = unit.declarations.whereType<ClassDeclaration>();
    if (holders.isEmpty) {
      warnings.add(
        _skippedFactoryWarning(
          name,
          methodSource,
          'no class declaration to hold the method',
        ),
      );
      return null;
    }
    final holder = holders.first;
    final methods = holder.body.childEntities.whereType<MethodDeclaration>();
    if (methods.isEmpty) {
      warnings.add(
        _skippedFactoryWarning(name, methodSource, 'no method declaration'),
      );
      return null;
    }
    final method = methods.first;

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
}
