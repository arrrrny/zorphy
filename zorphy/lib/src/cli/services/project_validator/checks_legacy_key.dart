/// Legacy composite-key base and scalar key checks.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

/// The SCALAR `principalKey` a class's `@ZorphyEntity` names, or `null`.
///
/// The annotation argument is read as SOURCE, so both the bare (`#id`) and the
/// prefixed (`z.#id`) shapes resolve, and a composite list (`[#a, #b]`)
/// answers `null` — it is already the correct model.
String? _scalarPrincipalKeyOf(ClassDeclaration declaration) {
  for (final metadata in declaration.metadata) {
    final decorator = metadata.name;
    final typeName = decorator is PrefixedIdentifier
        ? decorator.identifier.name
        : decorator.name;
    if (typeName != 'ZorphyEntity') continue;
    for (final argument
        in metadata.arguments?.arguments ?? const <Expression>[]) {
      if (argument is! NamedArgument) continue;
      if (argument.name.lexeme != 'principalKey') continue;
      final source = argument.argumentExpression.toSource().trim();
      final match = RegExp(r'^#([A-Za-z_$][A-Za-z0-9_$]*)$')
          .firstMatch(source);
      return match?.group(1);
    }
  }
  return null;
}

/// The expression a concatenation candidate carries, whatever node shape it
/// arrived in — a variable initializer, a constructor field initializer or a
/// getter body.
Expression? _initializerExpression(AstNode node) => switch (node) {
  VariableDeclaration(:final initializer) => initializer,
  ConstructorFieldInitializer(:final expression) => expression,
  MethodDeclaration(:final body) when body is ExpressionFunctionBody =>
    body.expression,
  _ => null,
};

/// The class fields an expression concatenates, in source order.
///
/// Walks string interpolations and `+` chains only: a plain `field` reference
/// on its own is an alias, not a concatenation, and reporting it would flag
/// every entity whose key forwards to one field.
List<String> _concatenationParts(
  Expression? expression,
  Set<String> candidates,
) {
  final parts = <String>[];
  void walk(Expression? node) {
    switch (node) {
      case null:
        return;
      case StringInterpolation(:final elements):
        // Only an interpolation names a field; the literal segments are
        // text, and `contains` over them reports `'valid-$sku'` as the
        // concatenation `id + sku` whenever a short field name (`id`) is
        // declared anywhere in the unit. Literal text never names a field.
        for (final element in elements) {
          if (element is InterpolationExpression) walk(element.expression);
        }
      case BinaryExpression(
            :final operator,
            :final leftOperand,
            :final rightOperand,
          )
          when operator.lexeme == '+':
        walk(leftOperand);
        walk(rightOperand);
      case SimpleIdentifier(:final name) when candidates.contains(name):
        if (!parts.contains(name)) parts.add(name);
      default:
        return;
    }
  }

  walk(expression);
  return parts;
}

extension _ProjectValidatorLegacyKey on ProjectValidator {
  /// ZORPHY_E007 — a hierarchy still parameterized with the UNTYPED composite
  /// key map (zorphy#997).
  ///
  /// Before the typed key existed, a composite identity made
  /// `ZorphyEntityBase<Map<String, Object?>>`, so every `K`-keyed API accepted
  /// any map and a read with one component missing compiled. The generated key
  /// is now a record (`ZorphyEntityBase<ListingKey>`); a source still naming
  /// the map is stale (a hand-written base, or output from an old generator)
  /// and is reported with the regeneration as its fix.
  List<ValidationFinding> _checkLegacyCompositeKeyBase(
    String filePath,
    String content, {
    ({CompilationUnit unit, LineInfo lineInfo})? parsed,
  }) {
    final findings = <ValidationFinding>[];
    final AST = parsed ?? _parse(content);
    if (AST == null) return findings;
    final info = AST.lineInfo;

    for (final declaration in AST.unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      final types = <NamedType>[
        if (declaration.extendsClause case final clause?) clause.superclass,
        if (declaration.implementsClause case final clause?)
          ...clause.interfaces,
        if (declaration.withClause case final clause?) ...clause.mixinTypes,
      ];
      for (final type in types) {
        final source = type.toSource().replaceAll(RegExp(r'\s+'), '');
        if (source != 'ZorphyEntityBase<Map<String,Object?>>') continue;
        final location = info.getLocation(type.offset);
        findings.add(
          ValidationFinding(
            message:
                '[ZORPHY_E007] '
                '${declaration.namePart.typeName.lexeme} still parameterizes '
                'its archetype base with the untyped composite key '
                '`Map<String, Object?>` at '
                '$filePath:${location.lineNumber}:${location.columnNumber}.\n'
                '  --> fix: regenerate with `zorphy build` and use the '
                'generated `<Entity>Key` record.',
            severity: ValidationSeverity.warning,
            filePath: filePath,
            lineNumber: location.lineNumber,
            fixSuggestion:
                'regenerate with `zorphy build` and use the generated '
                '`<Entity>Key` record',
          ),
        );
      }
    }
    return findings;
  }

}
