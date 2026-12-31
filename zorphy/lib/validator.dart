/// Programmatic, in-memory validator for Zorphy v3 archetypes (issue #601).
///
/// Layer 0 is the only layer allowed to know archetype rules. This library is
/// the pure-Dart AST validator Layer 2's Gate 2 consumes to reject an invalid
/// archetype **before** any file is written to disk — without `build_runner`,
/// without `pub`, and without touching the filesystem.
///
/// It depends on nothing beyond `package:analyzer`: the source is parsed with
/// [parseString] and inspected as a syntax tree, so no package resolution or
/// element model is required.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/line_info.dart';

import 'src/canonical_json.dart';
import 'src/parser/polymorphic_ir.dart' show ZorphyDiagnosticCode;

export 'src/parser/polymorphic_ir.dart' show ZorphyDiagnosticCode;

/// How serious a [ZorphyDiagnostic] is.
enum ZorphyDiagnosticSeverity { error, warning }

/// One problem the validator found in a source file.
final class ZorphyDiagnostic {
  /// The stable wire code, from the central registry
  /// ([ZorphyDiagnosticCode]; issue #1453).
  final ZorphyDiagnosticCode code;

  /// The severity of this diagnostic.
  final ZorphyDiagnosticSeverity severity;

  /// Human-readable detail, with no trailing period.
  final String message;

  /// A short hint at how to fix the problem.
  final String fixHint;

  /// The file the source came from, when the caller supplied one.
  final String? filePath;

  /// The 1-based line of the offending token.
  final int line;

  /// The 1-based column of the offending token.
  final int column;

  const ZorphyDiagnostic({
    required this.code,
    required this.severity,
    required this.message,
    required this.fixHint,
    this.filePath,
    required this.line,
    required this.column,
  });

  /// The wire code (`ZORPHY_E001`, ...), derived from the central registry
  /// (issue #1453).
  String get codeName => code.codeName;

  /// `ZORPHY_E004 [error] nodes.dart:5:3 — message (fix: hint)`
  String render() {
    final where = filePath == null ? '' : '$filePath:';
    return '${code.codeName} [${severity.name}] $where$line:$column — $message '
        '(fix: $fixHint)';
  }

  @override
  String toString() => render();
}

/// Pure-Dart AST validator, runnable in memory before any write.
///
/// A [ZorphyDiagnostic.code] is a stable contract:
///
/// - `ZORPHY_L0_MISSING_DOLLAR_PREFIX` — an archetype class name lacks the v3
///   `$` prefix (L0-001).
/// - `ZORPHY_L0_MISSING_PART_DIRECTIVE` — a file declaring an archetype has no
///   matching `part '<file>.zorphy.dart';` directive.
/// - `ZORPHY_E004` — an `@ZorphyIntent` field's type has no canonical JSON form
///   (L0-002 allowlist).
/// - `ZORPHY_L0_MISSING_REPLAY_SAFE` — an `@ZorphyIntent` omits the required
///   `replaySafe` argument.
final class ZorphyArchetypeValidator {
  const ZorphyArchetypeValidator();

  /// The five v3 archetype annotation names.
  static const _archetypeAnnotations = <String>{
    'ZorphyEntity',
    'ZorphyState',
    'ZorphyUnion',
    'ZorphyIntent',
    'ZorphyValue',
  };

  /// Validates [source] and returns every diagnostic found, in source order.
  ///
  /// [filePath] is attached to each diagnostic for reporting only — it is
  /// never read from disk. When [requirePartDirective] is `true` (the default)
  /// a file that declares an archetype must also declare the matching
  /// `part '<basename>.zorphy.dart';` directive; because that check needs the
  /// file's basename, [filePath] is required in that case and an archetype
  /// source validated without one throws an [ArgumentError] rather than
  /// silently skipping the rule.
  List<ZorphyDiagnostic> validateSource(
    String source, {
    String? filePath,
    bool requirePartDirective = true,
  }) {
    final parsed = parseString(content: source, throwIfDiagnostics: false);
    final unit = parsed.unit;
    final diagnostics = <ZorphyDiagnostic>[];

    final hasArchetype = _validateClasses(unit, filePath, diagnostics);
    if (requirePartDirective && hasArchetype) {
      if (filePath == null) {
        throw ArgumentError(
          'requirePartDirective is true but filePath is null; the part-directive '
          'check needs a file path to derive the expected part name. Pass '
          'filePath, or set requirePartDirective: false to validate in memory '
          'without the part check.',
        );
      }
      _validatePartDirective(unit, filePath, diagnostics);
    }

    return diagnostics;
  }

  /// Walks every class, validating archetype-annotated ones.
  ///
  /// Returns whether any class carried an archetype annotation.
  bool _validateClasses(
    CompilationUnit unit,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final lineInfo = unit.lineInfo;
    var hasArchetype = false;
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      final annotation = _archetypeAnnotationOf(declaration);
      if (annotation == null) continue;
      hasArchetype = true;

      _validateDollarPrefix(
        declaration,
        annotation,
        lineInfo,
        filePath,
        diagnostics,
      );
      if (_annotationSimpleName(annotation) == 'ZorphyEntity') {
        // A subtype inherits its root's principalKey (the resolver applies the
        // required-key check only to roots: resolve_phases.dart:97), so only a
        // root with no supertype clause declares one. Skipping supertypes stops
        // the false E001 on entities that extend/implement a parent (finding on
        // #1453: e.g. $OrderNotification implements $Notification).
        final isRoot =
            declaration.extendsClause == null &&
            declaration.implementsClause == null &&
            declaration.withClause == null;
        if (isRoot) {
          _validatePrincipalKey(
            declaration,
            annotation,
            lineInfo,
            filePath,
            diagnostics,
          );
        }
      }
      _validateIntent(declaration, annotation, lineInfo, filePath, diagnostics);
    }
    return hasArchetype;
  }

  /// L0-001 — the class name must carry the `$` prefix.
  void _validateDollarPrefix(
    ClassDeclaration declaration,
    Annotation annotation,
    LineInfo lineInfo,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final name = declaration.namePart.typeName.lexeme;
    if (name.startsWith(r'$')) return;
    final offset = declaration.namePart.typeName.offset;
    diagnostics.add(
      ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.l0MissingDollarPrefix,
        severity: ZorphyDiagnosticSeverity.error,
        message:
            'archetype class "$name" must carry the v3 "\$" prefix '
            '(declared as \$$name)',
        fixHint: 'rename the class to \$$name',
        filePath: filePath,
        line: lineInfo.getLocation(offset).lineNumber,
        column: lineInfo.getLocation(offset).columnNumber,
      ),
    );
  }

  /// ZORPHY_E004 + missing `replaySafe` for an `@ZorphyIntent`.
  void _validateIntent(
    ClassDeclaration declaration,
    Annotation annotation,
    LineInfo lineInfo,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    if (_annotationSimpleName(annotation) != 'ZorphyIntent') return;

    _validateReplaySafe(
      declaration,
      annotation,
      lineInfo,
      filePath,
      diagnostics,
    );

    for (final member in declaration.body.members) {
      if (member is FieldDeclaration) {
        if (member.isStatic) continue; // static members are not payload
        final type = member.fields.type;
        if (type == null) continue;
        // A field declaration may bind several variables (`DateTime x, y;`);
        // they share one type, so every declared name must be checked.
        for (final variable in member.fields.variables) {
          _validateFieldType(
            type,
            variable.name.lexeme,
            variable.name.offset,
            lineInfo,
            filePath,
            diagnostics,
          );
        }
      } else if (member is MethodDeclaration && member.isGetter) {
        if (member.isStatic) continue; // static getters are not payload
        final type = member.returnType;
        if (type == null) continue;
        _validateFieldType(
          type,
          member.name.lexeme,
          member.name.offset,
          lineInfo,
          filePath,
          diagnostics,
        );
      }
    }
  }

  /// Emits a `ZORPHY_E004` diagnostic when [type] has no canonical JSON form.
  void _validateFieldType(
    TypeAnnotation type,
    String memberName,
    int nameOffset,
    LineInfo lineInfo,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final typeText = type.toSource();
    if (hasCanonicalJsonForm(typeText)) return;
    diagnostics.add(
      ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e004FieldNotEncodable,
        severity: ZorphyDiagnosticSeverity.error,
        message:
            'intent field "$memberName" has type "$typeText" with no '
            'canonical JSON form; an intent field must be null, bool, num, '
            'String, Map<String, Object?> or a List of those',
        fixHint:
            'change the field type to a canonical JSON type, or move the '
            'field off the @ZorphyIntent',
        filePath: filePath,
        line: lineInfo.getLocation(nameOffset).lineNumber,
        column: lineInfo.getLocation(nameOffset).columnNumber,
      ),
    );
  }

  /// The required `replaySafe` argument on an `@ZorphyIntent`.
  void _validateReplaySafe(
    ClassDeclaration declaration,
    Annotation annotation,
    LineInfo lineInfo,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final arguments = annotation.arguments;
    final hasReplaySafe =
        arguments != null &&
        arguments.arguments.any(
          (a) => a is NamedArgument && a.name.lexeme == 'replaySafe',
        );
    if (hasReplaySafe) return;
    final offset = annotation.offset;
    diagnostics.add(
      ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.l0MissingReplaySafe,
        severity: ZorphyDiagnosticSeverity.error,
        message:
            '@ZorphyIntent on "${declaration.namePart.typeName.lexeme}" is '
            'missing the required "replaySafe" argument',
        fixHint: 'add replaySafe: true or replaySafe: false to @ZorphyIntent',
        filePath: filePath,
        line: lineInfo.getLocation(offset).lineNumber,
        column: lineInfo.getLocation(offset).columnNumber,
      ),
    );
  }

  /// ZORPHY_E001 — an `@ZorphyEntity` root must declare a `principalKey`
  /// naming a non-nullable `String`/`int` field (issue #1453; mirrors the
  /// resolver's `e001MissingPrincipalKey`).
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

  /// A file declaring an archetype must declare the matching part directive.
  void _validatePartDirective(
    CompilationUnit unit,
    String? filePath,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final base = _basename(filePath);
    if (base == null) return;
    final expected = _normalizePartUri('$base.zorphy.dart');
    for (final directive in unit.directives) {
      if (directive is PartDirective &&
          _normalizePartUri(directive.uri.stringValue) == expected) {
        return;
      }
    }
    final offset = unit.directives.isEmpty ? 0 : unit.directives.first.offset;
    diagnostics.add(
      ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.l0MissingPartDirective,
        severity: ZorphyDiagnosticSeverity.error,
        message:
            "file declares a Zorphy archetype but has no part directive for "
            "'$expected'",
        fixHint: "add `part '$expected';` beside the library's imports",
        filePath: filePath,
        line: unit.lineInfo.getLocation(offset).lineNumber,
        column: unit.lineInfo.getLocation(offset).columnNumber,
      ),
    );
  }

  /// The archetype annotation on [declaration], or `null` when it carries none.
  /// The annotation's simple name with any import prefix stripped
  /// (`z.ZorphyIntent` -> `ZorphyIntent`, issue #1453: the validator must not
  /// skip a prefixed archetype annotation).
  String _annotationSimpleName(Annotation annotation) {
    final name = annotation.name;
    if (name is PrefixedIdentifier) return name.identifier.name;
    if (name is SimpleIdentifier) return name.name;
    return name.toSource().split('.').last;
  }

  Annotation? _archetypeAnnotationOf(ClassDeclaration declaration) {
    for (final metadata in declaration.metadata) {
      if (_archetypeAnnotations.contains(_annotationSimpleName(metadata))) {
        return metadata;
      }
    }
    return null;
  }

  /// The file's basename without its extension, or `null` when [filePath] is
  /// absent or has no basename. Both separators are treated as separators, so a
  /// Windows path (`C:\proj\lib\nodes.dart`) resolves to `nodes` (#1568).
  static String? _basename(String? filePath) {
    if (filePath == null || filePath.isEmpty) return null;
    final normalized = filePath.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    final name = slash < 0 ? normalized : normalized.substring(slash + 1);
    if (name.isEmpty) return null;
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  /// The part URI in comparable form: path separators unified to `/` and a
  /// leading `./` dropped, so `'./nodes.zorphy.dart'`, `'.\\nodes.zorphy.dart'`
  /// and `'nodes.zorphy.dart'` all name the same beside-the-file part (#1568).
  /// A null URI normalizes to `''`, which never equals a real part (fail-closed).
  static String _normalizePartUri(String? uri) {
    if (uri == null) return '';
    var normalized = uri.replaceAll('\\', '/');
    if (normalized.startsWith('./')) normalized = normalized.substring(2);
    return normalized;
  }
}
