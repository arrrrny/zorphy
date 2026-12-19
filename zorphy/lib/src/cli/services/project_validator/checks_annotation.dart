/// Annotation detection and parsing helpers.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

/// Parse [content] once, returning the unit and its [LineInfo], or `null`
/// when the analyzer rejects it. Callers fall back to string search on
/// `null` (issue #383).
({CompilationUnit unit, LineInfo lineInfo})? _parse(String content) {
  try {
    final parsed = parseString(content: content);
    return (unit: parsed.unit, lineInfo: parsed.lineInfo);
  } on ArgumentError catch (_) {
    // Invalid source is rejected by the analyzer with an ArgumentError
    // (measured on analyzer 14); any other failure is a real error, not a
    // parse rejection, and is not swallowed.
    return null;
  }
}

CompilationUnit? _parseUnit(String content) => _parse(content)?.unit;

/// The archetype decorators whose class name must carry the `$` prefix
/// (issue #599). `@ZorphyUnion` lowers to a value and is diagnosed by the
/// resolver (`hierarchy_resolver.dart` `_resolveSubtree`), so it belongs
/// here too — otherwise `zorphy validate` and the generator disagree.
const _archetypeDecorators = {
  'ZorphyEntity',
  'ZorphyValue',
  'ZorphyUnion',
  'ZorphyState',
  'ZorphyIntent',
};

extension _ProjectValidatorAnnotation on ProjectValidator {
  /// Check if the file content has a v3 archetype annotation
  /// (`@ZorphyEntity` / `@ZorphyValue` / `@ZorphyUnion` / `@ZorphyState` /
  /// `@ZorphyIntent`), not in comments or string literals.
  bool _hasZorphyAnnotation(String content, [CompilationUnit? unit]) {
    unit ??= _parseUnit(content);
    if (unit == null) {
      // If parsing fails, fall back to string search to avoid missing files
      return content.contains('@Zorphy');
    }

    for (final declaration in unit.declarations) {
      if (declaration is ClassDeclaration) {
        for (final metadata in declaration.metadata) {
          // Compare the final name component so a prefixed annotation
          // (`@z.ZorphyEntity`) is detected too — otherwise a file that uses
          // only an aliased import is skipped and gets no ZORPHY_E001.
          final name = metadata.name.name.split('.').last;
          if (name.startsWith('Zorphy')) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// ZORPHY_E009 — `@ZorphyEntity` placed on a class with type parameters
  /// (zorphy#1060).
  ///
  /// A generic entity is never a persisted aggregate root: `ZfaTypeRegistry`
  /// keys descriptors by a closed runtime `Type` and a deterministic wire
  /// identity, while a generic type is an open parametric envelope. The
  /// entity descriptor generator deliberately excludes every generic node
  /// (no `descriptor<T>`, no `<Entity>Patch<T>`), so the annotation buys no
  /// identity, patch or descriptor surface. The supported spellings for a
  /// generic archetype are `@ZorphyValue<T>` and `@ZorphyState<T>`, which do
  /// get the ZRP-009 codec surface. Reported as a WARNING with those two as
  /// the fix, because the source still generates.
  List<ValidationFinding> _checkGenericEntity(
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
      final typeParameters = declaration.namePart.typeParameters;
      if (typeParameters == null || typeParameters.typeParameters.isEmpty) {
        continue;
      }
      final isEntity = declaration.metadata.any((metadata) {
        final decorator = metadata.name;
        final typeName = decorator is PrefixedIdentifier
            ? decorator.identifier.name
            : decorator.name;
        return typeName == 'ZorphyEntity';
      });
      if (!isEntity) continue;
      final name = declaration.namePart.typeName.lexeme;
      final parameters = typeParameters.typeParameters
          .map((parameter) => parameter.name.lexeme)
          .join(', ');
      final location = info.getLocation(declaration.namePart.offset);
      findings.add(
        ValidationFinding(
          message:
              '[ZORPHY_E009] Generic entity "$name<$parameters>" at '
              '$filePath:${location.lineNumber}:${location.columnNumber}.\n'
              '  --> fix: a generic archetype is a value or a state envelope, '
              'not a persisted entity root — declare it as '
              '`@ZorphyValue<$parameters>` or `@ZorphyState<$parameters>`.',
          severity: ValidationSeverity.warning,
          filePath: filePath,
          lineNumber: location.lineNumber,
          fixSuggestion:
              'use `@ZorphyValue` or `@ZorphyState` for a generic archetype',
        ),
      );
    }
    return findings;
  }
}
