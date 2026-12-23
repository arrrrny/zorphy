/// The index consistency check.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

extension _ProjectValidatorIndexes on ProjectValidator {
  /// ZORPHY_E007 / ZORPHY_W001 (issue #996) over one source file.
  ///
  /// An `@ZorphyIndex` component must name a field the entity's `$<Name>`
  /// contract declares, an index may not repeat a component or be empty, and
  /// an index may only be declared on the entity root. A field compared with
  /// `equals` and covered by no declared index (an identity component, or the
  /// leading component of an index) is a warning carrying the `fixHint`.
  /// AST-only, like the concatenated-key check beside it.
  List<ValidationFinding> _checkIndexes(
    String filePath,
    String content, {
    ({CompilationUnit unit, LineInfo lineInfo})? parsed,
  }) {
    final findings = <ValidationFinding>[];
    final ast = parsed ?? _parse(content);
    if (ast == null) return findings;
    final unit = ast.unit;
    final info = ast.lineInfo;
    final classes = [
      for (final declaration in unit.declarations)
        if (declaration is ClassDeclaration) declaration,
    ];

    Set<String> declaredFieldsOf(String entityName) {
      final names = <String>{};
      for (final owner in classes) {
        // The entity's field contract is the `$<Name>` interface (and the
        // concrete `<Name>` class) itself. A loose `contains(entityName)`
        // match also accepts `$<Name>Item`, `<Name>Query`, `_<Name>Impl`, …
        // whose members are NOT the entity's contract, which both silences a
        // real E007 and accepts a field the generator rejects (issue #996).
        final className = owner.namePart.typeName.lexeme;
        if (className != entityName && className != '\$$entityName') continue;
        for (final member in owner.body.members) {
          if (member is FieldDeclaration) {
            for (final variable in member.fields.variables) {
              names.add(variable.name.lexeme);
            }
          } else if (member is MethodDeclaration && member.isGetter) {
            names.add(member.name.lexeme);
          }
        }
      }
      return names;
    }

    /// Whether [declaration] is a SUBTYPE of another Zorphy entity.
    ///
    /// The descriptor and `<Entity>Indexes` registry are emitted for the root
    /// only, so an index declared below it would never reach a descriptor;
    /// the generator rejects that placement, and the validator reports the
    /// same thing instead of a misleading "declares no field".
    bool isEntitySubtype(ClassDeclaration declaration) {
      final supertypes = <String>[
        if (declaration.extendsClause != null)
          declaration.extendsClause!.superclass.name.lexeme,
        if (declaration.implementsClause != null)
          for (final type in declaration.implementsClause!.interfaces)
            type.name.lexeme,
      ];
      return supertypes.any((name) => name.startsWith(r'$'));
    }

    for (final declaration in classes) {
      final indexes = _indexComponentsOf(declaration);
      if (indexes == null) continue;
      final entityName = declaration.namePart.typeName.lexeme.replaceAll(
        r'$',
        '',
      );
      final location = info.getLocation(declaration.offset);
      if (isEntitySubtype(declaration)) {
        for (var i = 0; i < indexes.length; i++) {
          findings.add(
            ValidationFinding(
              message:
                  '[ZORPHY_E007] $entityName declares @ZorphyIndex at '
                  '$filePath:${location.lineNumber}:${location.columnNumber}, '
                  'but indexes are only supported on the entity root.\n'
                  '  --> fix: move the index to the root entity.',
              severity: ValidationSeverity.error,
              filePath: filePath,
              lineNumber: location.lineNumber,
              fixSuggestion: 'move the index to the root entity',
            ),
          );
        }
        continue;
      }
      final declared = declaredFieldsOf(entityName);
      final principalKeys = _principalKeyComponentsOf(declaration);
      // An identity field is inherently indexed, and a store can only use a
      // composite index for a LEFT-MOST prefix query, so a field is covered
      // when it is a principal-key component or leads an index (issue #996).
      final indexed = <String>{
        ...principalKeys,
        for (final index in indexes)
          if (index.isNotEmpty) index.first,
      };

      for (final index in indexes) {
        if (index.isEmpty) {
          findings.add(
            ValidationFinding(
              message:
                  '[ZORPHY_E007] $entityName declares an empty @ZorphyIndex '
                  'at $filePath:${location.lineNumber}:${location.columnNumber}.\n'
                  '  --> fix: name at least one #field in @ZorphyIndex.',
              severity: ValidationSeverity.error,
              filePath: filePath,
              lineNumber: location.lineNumber,
              fixSuggestion: 'name at least one #field in @ZorphyIndex',
            ),
          );
          continue;
        }
        final seen = <String>{};
        for (final component in index) {
          if (!seen.add(component)) {
            findings.add(
              ValidationFinding(
                message:
                    '[ZORPHY_E007] $entityName index lists "$component" more '
                    'than once at '
                    '$filePath:${location.lineNumber}:${location.columnNumber}.\n'
                    '  --> fix: declare each component once per index.',
                severity: ValidationSeverity.error,
                filePath: filePath,
                lineNumber: location.lineNumber,
                fixSuggestion: 'declare each component once per index',
              ),
            );
            continue;
          }
          final problem = component.contains('.') || component.isEmpty
              ? _nestedPathProblem(entityName, component, declared, classes)
              : (declared.contains(component)
                    ? null
                    : 'the entity declares no field "$component"');
          if (problem != null) {
            findings.add(
              ValidationFinding(
                message:
                    '[ZORPHY_E007] $entityName index names "$component" '
                    'at $filePath:${location.lineNumber}:${location.columnNumber}, '
                    'but $problem.\n'
                    '  --> fix: add the field/getter or remove it from the index.',
                severity: ValidationSeverity.error,
                filePath: filePath,
                lineNumber: location.lineNumber,
                fixSuggestion:
                    'declare `$component` or remove it from the index',
              ),
            );
          }
        }
      }

      for (final (field, offset) in _equalityQueries(unit, entityName)) {
        if (!declared.contains(field) || indexed.contains(field)) continue;
        final at = info.getLocation(offset);
        findings.add(
          ValidationFinding(
            message:
                '[ZORPHY_W001] $entityName compares "$field" with equals at '
                '$filePath:${at.lineNumber}:${at.columnNumber}, but no index '
                'covers it.\n'
                '  --> fix: declare `@ZorphyIndex(#$field)` on $entityName.',
            severity: ValidationSeverity.warning,
            filePath: filePath,
            lineNumber: at.lineNumber,
            fixSuggestion: 'declare `@ZorphyIndex(#$field)` on $entityName',
          ),
        );
      }
    }
    return findings;
  }
}
