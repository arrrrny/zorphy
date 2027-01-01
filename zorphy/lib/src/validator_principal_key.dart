part of '../validator.dart';

/// Principal-key validation for [ZorphyArchetypeValidator] — the
/// `principalKey` argument check, its problem reporting, component
/// extraction and member lookup — split out of `validator.dart` under
/// the #1581 LOC ceiling (issue #1581). Pure relocation: identical
/// bodies and behaviour, private extension, no public API change.
extension _ZorphyValidatorPrincipalKey on ZorphyArchetypeValidator {
  void _validatePrincipalKey(
    ClassDeclaration declaration,
    Annotation annotation,
    LineInfo lineInfo,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final argumentList = annotation.arguments;
    final args = <Argument>[
      if (argumentList != null) ...argumentList.arguments,
    ];
    NamedArgument? keyArg;
    for (final a in args) {
      if (a is NamedArgument && a.name.lexeme == 'principalKey') {
        keyArg = a;
        break;
      }
    }
    if (keyArg == null) {
      final offset = annotation.offset;
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
          severity: ZorphyDiagnosticSeverity.error,
          message:
              '@ZorphyEntity on "${declaration.namePart.typeName.lexeme}" is '
              'missing the required "principalKey"; declare one (e.g. '
              'principalKey: #id, or a composite principalKey: '
              '[#sellerId, #sku])',
          fixHint: 'add principalKey: #id (or a list of components)',
          filePath: filePath,
          line: lineInfo.getLocation(offset).lineNumber,
          column: lineInfo.getLocation(offset).columnNumber,
        ),
      );
      return;
    }
    // Resolver parity (resolve_phases.dart:130-140): a COMPOSITE key may have
    // nullable components; a SCALAR key must be non-nullable. Literal symbol
    // components are checked; constant expressions Layer 0 cannot evaluate are
    // deferred to the resolver (findings on #1453).
    final components = _principalKeyComponents(keyArg.argumentExpression);
    final composite = components.length > 1;
    for (final key in components) {
      if (key == null) continue; // deferred constant reference — resolver's job
      if (key.isEmpty) {
        _principalKeyProblem(
          declaration,
          annotation,
          lineInfo,
          filePath,
          diagnostics,
          'principalKey is not a #field symbol or a list of them',
        );
        continue;
      }
      final member = _memberInfo(declaration, key);
      if (!member.exists) {
        _principalKeyProblem(
          declaration,
          annotation,
          lineInfo,
          filePath,
          diagnostics,
          'principalKey "$key" names no field on the entity',
        );
        continue;
      }
      final typeSrc = member.typeSrc;
      if (typeSrc == null) continue; // inferred type — resolver resolves it
      final base = typeSrc.replaceAll('?', '').split('<').first.trim();
      final nullable = typeSrc.contains('?');
      if (base != 'String' && base != 'int') {
        _principalKeyProblem(
          declaration,
          annotation,
          lineInfo,
          filePath,
          diagnostics,
          'principalKey "$key" must be a String or int field',
        );
      } else if (nullable && !composite) {
        _principalKeyProblem(
          declaration,
          annotation,
          lineInfo,
          filePath,
          diagnostics,
          'principalKey "$key" must be a non-nullable String or int field',
        );
      }
      // nullable composite component, or non-nullable String/int — OK
    }
  }

  void _principalKeyProblem(
    ClassDeclaration declaration,
    Annotation annotation,
    LineInfo lineInfo,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
    String problem,
  ) {
    final offset = annotation.offset;
    diagnostics.add(
      ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
        severity: ZorphyDiagnosticSeverity.error,
        message:
            '@ZorphyEntity on "${declaration.namePart.typeName.lexeme}" '
            'principalKey is invalid: $problem',
        fixHint: 'declare principalKey over non-nullable String/int fields',
        filePath: filePath,
        line: lineInfo.getLocation(offset).lineNumber,
        column: lineInfo.getLocation(offset).columnNumber,
      ),
    );
  }

  /// The principalKey components as literal symbol names, or `null` for a
  /// constant expression Layer 0 cannot evaluate (deferred to the resolver, per
  /// the finding on #1453). A `[#a, #b]` list yields one entry per element; a
  /// non-list non-symbol yields a single deferred entry.
  List<String?> _principalKeyComponents(Expression expression) {
    String? nameOf(Expression node) {
      if (node is! SymbolLiteral) return null; // constant reference — defer
      final src = node.toSource().trim();
      return src.startsWith('#') ? src.substring(1) : src;
    }

    if (expression is ListLiteral) {
      return [
        for (final e in expression.elements) e is Expression ? nameOf(e) : null,
      ];
    }
    final single = nameOf(expression);
    return single == null ? [null] : [single];
  }

  /// Whether [name] exists on [declaration] (field or getter) and, when the
  /// declaration spells its type, that type source. A member that exists with
  /// an INFERRED type (no annotation, e.g. `final id = 'x';` or `get id =>
  /// 'x';`) reports `exists: true, typeSrc: null` so the caller defers the type
  /// check instead of falsely reporting a missing member (finding on #1453).
  ({bool exists, String? typeSrc}) _memberInfo(
    ClassDeclaration declaration,
    String name,
  ) {
    for (final member in declaration.body.members) {
      if (member is FieldDeclaration) {
        for (final v in member.fields.variables) {
          if (v.name.lexeme == name) {
            return (exists: true, typeSrc: member.fields.type?.toSource());
          }
        }
      } else if (member is MethodDeclaration &&
          member.isGetter &&
          member.name.lexeme == name) {
        return (exists: true, typeSrc: member.returnType?.toSource());
      }
    }
    return (exists: false, typeSrc: null);
  }
}
