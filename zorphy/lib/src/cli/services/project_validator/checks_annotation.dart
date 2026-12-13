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
  } catch (_) {
    // Invalid source throws out of the analyzer (ArgumentError today); the
    // exact type is not part of the contract, so every failure is `null`.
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

}
