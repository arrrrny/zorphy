/// Archetype prefix and concatenated principal-key checks.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

extension _ProjectValidatorPrefix on ProjectValidator {
  /// Check that every archetype-annotated class is declared with the `$`
  /// prefix (issue #599).
  ///
  /// A class declared without the prefix collides with the class zorphy emits
  /// from it, which the analyzer reports as a `duplicate_definition` cascade
  /// that never names the real cause. Reported here, before generation, with
  /// the file, line and column and the `--> fix:` line.
  ///
  /// Pass [parsed] (from the caller's single [_parse]) to avoid re-parsing.
  List<ValidationFinding> _checkArchetypePrefix(
    String filePath,
    String content, {
    ({CompilationUnit unit, LineInfo lineInfo})? parsed,
  }) {
    final findings = <ValidationFinding>[];
    final AST = parsed ?? _parse(content);
    if (AST == null) {
      // Unparseable source: the string-search fallback in
      // _hasZorphyAnnotation already keeps the file in scope; a prefix check
      // needs a real AST, so it is skipped rather than crashing (issue #383).
      return findings;
    }
    final unit = AST.unit;
    final info = AST.lineInfo;
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      final isArchetype = declaration.metadata.any((metadata) {
        final decorator = metadata.name;
        final typeName = decorator is PrefixedIdentifier
            ? decorator.identifier.name
            : decorator.name;
        return _archetypeDecorators.contains(typeName);
      });
      if (!isArchetype) continue;
      final name = declaration.namePart.typeName.lexeme;
      if (name.startsWith(r'$')) continue;
      final location = info.getLocation(declaration.namePart.offset);
      findings.add(
        ValidationFinding(
          message:
              '[ZORPHY_E001] Invalid archetype declaration "$name" at '
              '$filePath:${location.lineNumber}:${location.columnNumber}.\n'
              '  --> fix: declare the archetype as '
              '`abstract class \$$name` so zorphy can emit '
              '`final class $name`.',
          severity: ValidationSeverity.error,
          filePath: filePath,
          lineNumber: location.lineNumber,
          fixSuggestion: 'declare the archetype as `abstract class \$$name`',
        ),
      );
    }
    return findings;
  }

  /// ZORPHY_E006 — a MULTI-FIELD identity modelled as ONE concatenated
  /// `String` field (issue #843).
  ///
  /// The anti-pattern composite keys exist to replace: an identity such as
  /// `(sellerId, sku)` stored as `'$sellerId|$sku'`. It is untyped,
  /// collision-prone (a `|` inside a component shifts the boundary) and opaque
  /// on the wire — a receiver cannot address a component without splitting the
  /// string again. Reported as a WARNING with the composite form as the fix,
  /// because the source still runs; only the identity model is wrong.
  ///
  /// Detected structurally, never by name alone: a SCALAR `principalKey: #x`
  /// (a composite `[#a, #b]` is already correct) whose value — a constructor
  /// initializer, a field initializer or a getter body — concatenates two or
  /// more declared fields through a string interpolation or `+`. The whole UNIT
  /// is scanned, because the value normally lives on the generated-shaped
  /// `_Impl` class beside the declaration it fulfils. AST-only, so the check
  /// costs one parse and no resolution.
  List<ValidationFinding> _checkConcatenatedPrincipalKey(
    String filePath,
    String content, {
    ({CompilationUnit unit, LineInfo lineInfo})? parsed,
  }) {
    final findings = <ValidationFinding>[];
    final AST = parsed ?? _parse(content);
    if (AST == null) return findings;
    final unit = AST.unit;
    final info = AST.lineInfo;

    final classes = [
      for (final declaration in unit.declarations)
        if (declaration is ClassDeclaration) declaration,
    ];

    for (final declaration in classes) {
      final key = _scalarPrincipalKeyOf(declaration);
      if (key == null) continue;

      // Every field the unit declares is a candidate component: the value is
      // built from the same getters wherever it is written.
      final candidates = <String>{
        for (final owner in classes)
          for (final member in owner.body.members)
            if (member is FieldDeclaration)
              for (final variable in member.fields.variables)
                variable.name.lexeme,
        for (final owner in classes)
          for (final member in owner.body.members)
            if (member is MethodDeclaration && member.isGetter)
              member.name.lexeme,
      }..remove(key);

      void report(AstNode source) {
        final parts = _concatenationParts(
          _initializerExpression(source),
          candidates,
        );
        if (parts.length < 2) return;
        final location = info.getLocation(source.offset);
        final composite = parts.map((part) => '#$part').join(', ');
        findings.add(
          ValidationFinding(
            message:
                '[ZORPHY_E006] ${declaration.namePart.typeName.lexeme} '
                'models a multi-field identity as one concatenated String '
                '"$key" (${parts.join(' + ')}) at '
                '$filePath:${location.lineNumber}:${location.columnNumber}.\n'
                '  --> fix: declare the components instead — '
                '`principalKey: [$composite]`.',
            severity: ValidationSeverity.warning,
            filePath: filePath,
            lineNumber: location.lineNumber,
            fixSuggestion: 'declare `principalKey: [$composite]`',
          ),
        );
      }

      for (final owner in classes) {
        for (final member in owner.body.members) {
          if (member is ConstructorDeclaration) {
            for (final initializer in member.initializers) {
              if (initializer is ConstructorFieldInitializer &&
                  initializer.fieldName.name == key) {
                report(initializer);
              }
            }
          } else if (member is FieldDeclaration) {
            for (final variable in member.fields.variables) {
              if (variable.name.lexeme == key) report(variable);
            }
          } else if (member is MethodDeclaration &&
              member.isGetter &&
              member.name.lexeme == key) {
            report(member);
          }
        }
      }
    }
    return findings;
  }

}
