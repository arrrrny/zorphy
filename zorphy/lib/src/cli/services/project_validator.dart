/// Project validation service for zorphy.
///
/// Scans a Dart project for common Zorphy-related issues:
/// - Missing generated files (.zorphy.dart)
/// - Source files newer than generated counterparts (stale output)
/// - Missing part directives in source files
/// - Pub dependencies presence check
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/line_info.dart';

import '../models/validation_result.dart';

/// Runs all validation checks against a project directory and returns
/// an aggregated [ValidationResult].
class ProjectValidator {
  /// Root directory of the Dart project to validate.
  final String projectDir;

  /// Glob pattern for source directories to scan (relative to [projectDir]).
  final List<String> sourceDirs;

  ProjectValidator({required this.projectDir, List<String>? sourceDirs})
    : sourceDirs = sourceDirs ?? const ['lib'];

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

  /// Parse [content] once, returning the unit and its [LineInfo], or `null`
  /// when the analyzer rejects it. Callers fall back to string search on
  /// `null` (issue #383).
  static ({CompilationUnit unit, LineInfo lineInfo})? _parse(String content) {
    try {
      final parsed = parseString(content: content);
      return (unit: parsed.unit, lineInfo: parsed.lineInfo);
    } catch (_) {
      // Invalid source throws out of the analyzer (ArgumentError today); the
      // exact type is not part of the contract, so every failure is `null`.
      return null;
    }
  }

  static CompilationUnit? _parseUnit(String content) => _parse(content)?.unit;

  /// The archetype decorators whose class name must carry the `$` prefix
  /// (issue #599). `@ZorphyUnion` lowers to a value and is diagnosed by the
  /// resolver (`hierarchy_resolver.dart` `_resolveSubtree`), so it belongs
  /// here too — otherwise `zorphy validate` and the generator disagree.
  static const _archetypeDecorators = {
    'ZorphyEntity',
    'ZorphyValue',
    'ZorphyUnion',
    'ZorphyState',
    'ZorphyIntent',
  };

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

  /// The SCALAR `principalKey` a class's `@ZorphyEntity` names, or `null`.
  ///
  /// The annotation argument is read as SOURCE, so both the bare (`#id`) and the
  /// prefixed (`z.#id`) shapes resolve, and a composite list (`[#a, #b]`)
  /// answers `null` — it is already the correct model.
  static String? _scalarPrincipalKeyOf(ClassDeclaration declaration) {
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
  static Expression? _initializerExpression(AstNode node) => switch (node) {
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
  static List<String> _concatenationParts(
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

  /// Run all validation checks and return the result.
  ValidationResult validate() {
    final findings = <ValidationFinding>[];
    var filesScanned = 0;

    // 1. Pub dependencies check
    findings.addAll(_checkPubDependencies());

    // 2. Scan source files for @Zorphy annotations
    final annotatedFiles = <String>[];
    for (final dir in sourceDirs) {
      final absDir = p.join(projectDir, dir);
      final dirEntity = Directory(absDir);
      if (!dirEntity.existsSync()) continue;

      for (final file in dirEntity.listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        // Skip generated files
        if (file.path.endsWith('.zorphy.dart') ||
            file.path.endsWith('.g.dart') ||
            file.path.endsWith('.freezed.dart')) {
          continue;
        }

        filesScanned++;
        final content = file.readAsStringSync();
        final parsed = _parse(content);
        if (_hasZorphyAnnotation(content, parsed?.unit)) {
          annotatedFiles.add(file.path);
          // Check part directives
          findings.addAll(_checkPartDirectives(file.path, content));
          // Check archetype declarations carry the `$` prefix (issue #599)
          findings.addAll(
            _checkArchetypePrefix(file.path, content, parsed: parsed),
          );
          // Check a generic archetype is not declared as a persisted entity
          // root (zorphy#1060)
          findings.addAll(
            _checkGenericEntity(file.path, content, parsed: parsed),
          );
          // Check a multi-field identity is not modelled as one concatenated
          // String (issue #843)
          findings.addAll(
            _checkConcatenatedPrincipalKey(file.path, content, parsed: parsed),
          );
          // Check no hierarchy still declares the untyped composite key map
          // as its base type argument (zorphy#997)
          findings.addAll(
            _checkLegacyCompositeKeyBase(file.path, content, parsed: parsed),
          );
          // Check declared indexes (issue #996): an index over an undeclared
          // field is an error, an equality query no index covers is a warning.
          findings.addAll(_checkIndexes(file.path, content, parsed: parsed));
        }
      }
    }

    // 3. Check generated files for each annotated source
    for (final sourcePath in annotatedFiles) {
      findings.addAll(_checkGeneratedFiles(sourcePath));
    }

    return ValidationResult(
      findings: findings,
      validatedDir: projectDir,
      filesScanned: filesScanned,
    );
  }

  /// `@ZorphyIndex` declarations of [declaration], or `null` when the class
  /// is not an `@ZorphyEntity` (the only archetype that carries indexes).
  ///
  /// Each entry is the ordered component list of one annotation; a malformed
  /// component is dropped rather than stringified, exactly as the generator's
  /// own annotation reader lowers it (issue #996).
  static List<List<String>>? _indexComponentsOf(ClassDeclaration declaration) {
    var isEntity = false;
    final indexes = <List<String>>[];
    for (final metadata in declaration.metadata) {
      final decorator = metadata.name;
      final typeName = decorator is PrefixedIdentifier
          ? decorator.identifier.name
          : decorator.name;
      if (typeName == 'ZorphyEntity') isEntity = true;
      if (typeName != 'ZorphyIndex') continue;
      final arguments = metadata.arguments?.arguments ?? const <Argument>[];
      if (arguments.isEmpty) continue;
      final first = arguments.first;
      if (first is! Expression) continue;
      indexes.add(_symbolComponents(first));
    }
    return isEntity ? indexes : null;
  }

  /// The principal-key components a `@ZorphyEntity` declares, both shapes.
  static List<String> _principalKeyComponentsOf(ClassDeclaration declaration) {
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
        return _symbolComponents(argument.argumentExpression);
      }
    }
    return const [];
  }

  /// A `#field` symbol or an ordered `[#a, #b]` list as component names.
  static List<String> _symbolComponents(Expression expression) {
    String? nameOf(Expression node) {
      if (node is! SymbolLiteral) return null;
      final source = node.toSource().trim();
      return source.startsWith('#') ? source.substring(1) : source;
    }

    if (expression is ListLiteral) {
      return [
        for (final element in expression.elements)
          if (element is Expression)
            if (nameOf(element) case final name?) name,
      ];
    }
    final single = nameOf(expression);
    return single == null ? const [] : [single];
  }

  /// Fields compared with `equals` in [unit], as `(field, offset)` records,
  /// scoped to [entityName]: either through `<Entity>Fields.<field>` or a bare
  /// field identifier the entity declares.
  static List<(String, int)> _equalityQueries(
    CompilationUnit unit,
    String entityName,
  ) {
    final found = <(String, int)>[];
    final localNames = _localNames(unit);
    String? fieldOf(Expression target) {
      if (target is PrefixedIdentifier) {
        return target.prefix.name == '${entityName}Fields'
            ? target.identifier.name
            : null;
      }
      if (target is PropertyAccess) {
        final inner = target.target;
        if (inner is PrefixedIdentifier &&
            inner.prefix.name == '${entityName}Fields') {
          return target.propertyName.name;
        }
        return null;
      }
      if (target is SimpleIdentifier) {
        // A local (parameter or local variable) shadows a same-named entity
        // field: `helper(Comparator price) { price.equals(10); }` is not a
        // query on `Listing.price`. Over-approximating the local set only
        // ever drops a warning, never invents one.
        return localNames.contains(target.name) ? null : target.name;
      }
      return null;
    }

    void walk(AstNode node) {
      if (node is MethodInvocation &&
          node.methodName.name == 'equals' &&
          node.target != null) {
        final field = fieldOf(node.target!);
        if (field != null) found.add((field, node.offset));
      }
      for (final child in node.childEntities) {
        if (child is AstNode) walk(child);
      }
    }

    walk(unit);
    return found;
  }

  /// Every name bound locally in [unit] — function/method parameters and local
  /// variables (not fields). Used to keep a bare `x.equals(...)` receiver from
  /// being mistaken for an entity field `x`.
  static Set<String> _localNames(CompilationUnit unit) {
    final names = <String>{};
    void walk(AstNode node) {
      if (node is VariableDeclaration) {
        final list = node.parent;
        final owner = list?.parent;
        if (list is VariableDeclarationList &&
            owner is! FieldDeclaration &&
            owner is! TopLevelVariableDeclaration) {
          names.add(node.name.lexeme);
        }
      } else if (node is FormalParameterList) {
        for (final parameter in node.parameters) {
          final name = parameter.name;
          if (name != null) names.add(name.lexeme);
        }
      } else if (node is CatchClause) {
        final parameter = node.exceptionParameter;
        if (parameter != null) names.add(parameter.name.lexeme);
      }
      for (final child in node.childEntities) {
        if (child is AstNode) walk(child);
      }
    }

    walk(unit);
    return names;
  }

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
    final AST = parsed ?? _parse(content);
    if (AST == null) return findings;
    final unit = AST.unit;
    final info = AST.lineInfo;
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
          if (declared.contains(component)) continue;
          findings.add(
            ValidationFinding(
              message:
                  '[ZORPHY_E007] $entityName declares @ZorphyIndex(#$component) '
                  'at $filePath:${location.lineNumber}:${location.columnNumber}, '
                  'but the entity declares no field "$component".\n'
                  '  --> fix: add the field or remove it from @ZorphyIndex.',
              severity: ValidationSeverity.error,
              filePath: filePath,
              lineNumber: location.lineNumber,
              fixSuggestion:
                  'declare `$component` or remove it from @ZorphyIndex',
            ),
          );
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

  /// Check that zorphy and zorphy_annotation are in pubspec.yaml.
  ///
  /// Accepts packages declared in EITHER `dependencies` OR `dev_dependencies`
  /// (issue #979: the generator is dev-time, so `dev_dependencies` is correct).
  ///
  /// Uses simple line-based scanning rather than a YAML parser to avoid
  /// adding a dependency on the `yaml` package.
  List<ValidationFinding> _checkPubDependencies() {
    final findings = <ValidationFinding>[];
    final pubspecPath = p.join(projectDir, 'pubspec.yaml');
    final pubspecFile = File(pubspecPath);

    if (!pubspecFile.existsSync()) {
      findings.add(
        ValidationFinding(
          message: 'pubspec.yaml not found',
          severity: ValidationSeverity.error,
          filePath: projectDir,
          fixSuggestion: 'Ensure you are in a Dart/Flutter project root.',
        ),
      );
      return findings;
    }

    try {
      final lines = pubspecFile.readAsLinesSync();
      final depsSection = _yamlSectionLines(lines, 'dependencies');
      final devDepsSection = _yamlSectionLines(lines, 'dev_dependencies');

      if (depsSection == null && devDepsSection == null) {
        findings.add(
          ValidationFinding(
            message: 'No dependencies section found in pubspec.yaml',
            severity: ValidationSeverity.error,
            filePath: pubspecPath,
          ),
        );
        return findings;
      }

      final depsText = depsSection?.join('\n') ?? '';
      final devDepsText = devDepsSection?.join('\n') ?? '';
      final bothSections = '$depsText\n$devDepsText';

      // Check zorphy
      if (!_yamlKeyExists(bothSections, 'zorphy')) {
        findings.add(
          ValidationFinding(
            message: "'zorphy' not found in dependencies or dev_dependencies",
            severity: ValidationSeverity.error,
            filePath: pubspecPath,
            fixSuggestion: "Add 'zorphy' to dependencies or dev_dependencies in pubspec.yaml",
          ),
        );
      }

      // Check zorphy_annotation
      if (!_yamlKeyExists(bothSections, 'zorphy_annotation')) {
        findings.add(
          ValidationFinding(
            message: "'zorphy_annotation' not found in dependencies or dev_dependencies",
            severity: ValidationSeverity.error,
            filePath: pubspecPath,
            fixSuggestion: "Add 'zorphy_annotation' to dependencies or dev_dependencies in pubspec.yaml",
          ),
        );
      }

      // Check build_runner in dev_dependencies
      if (!_yamlKeyExists(devDepsText, 'build_runner')) {
        findings.add(
          ValidationFinding(
            message: "'build_runner' not found in dev_dependencies (required for code generation)",
            severity: ValidationSeverity.warning,
            filePath: pubspecPath,
            fixSuggestion: 'Add dev dependency: dart pub add dev:build_runner',
          ),
        );
      }
    } on FileSystemException catch (e) {
      findings.add(
        ValidationFinding(
          message: 'Failed to read pubspec.yaml: $e',
          severity: ValidationSeverity.error,
          filePath: pubspecPath,
        ),
      );
    }

    return findings;
  }

  /// Extract lines belonging to a YAML section (e.g. 'dependencies:').
  /// Returns the lines indented below the section header, or null if the
  /// section is not found.
  List<String>? _yamlSectionLines(List<String> allLines, String sectionName) {
    final header = '$sectionName:';
    final headerIdx = allLines.indexWhere((l) => l.trim() == header);
    if (headerIdx < 0) return null;

    final result = <String>[];
    final headerIndent = _leadingSpaces(allLines[headerIdx]);

    for (var i = headerIdx + 1; i < allLines.length; i++) {
      final line = allLines[i];
      // Blank lines neither belong to a key nor end the section; skipping them
      // keeps the joined text the same for the key scan below.
      if (line.trim().isEmpty) continue;
      final indent = _leadingSpaces(line);
      // A line at the same or lesser indentation ends the section
      if (indent <= headerIndent) break;
      result.add(line);
    }
    return result;
  }

  /// Returns the number of leading spaces in [line].
  int _leadingSpaces(String line) {
    var count = 0;
    for (final ch in line.runes) {
      if (ch == 0x20) {
        count++;
      } else {
        break;
      }
    }
    return count;
  }

  /// Check whether a YAML key exists at the start of any line.
  bool _yamlKeyExists(String yamlText, String key) {
    // Match a YAML key at the start of a line (with leading whitespace).
    // The key must be followed by ':' or whitespace+':' to avoid matching
    // 'zorphy_annotation' when looking for 'zorphy'.
    final pattern = RegExp(
      '^\\s*' + RegExp.escape(key) + '\\s*:',
      multiLine: true,
    );
    return pattern.hasMatch(yamlText);
  }

  /// Verify that a source file annotated with @Zorphy declares its
  /// `.zorphy.dart` part directive (or has the generated file).
  ///
  /// `zorphy create` emits `part '<name>.zorphy.dart';` and the builder writes
  /// that file; it is the sole Zorphy generated part (arrrrny/zorphy#1019). A
  /// `.g.dart` part belongs to source_gen's combining builder and the
  /// generators behind it (json_serializable, riverpod, freezed, …): it
  /// neither satisfies this check nor is reported by it.
  List<ValidationFinding> _checkPartDirectives(
    String filePath,
    String content,
  ) {
    final findings = <ValidationFinding>[];
    final base = p.basenameWithoutExtension(filePath);
    final zorphyPart = "$base.zorphy.dart";

    bool hasZorphyPart = false;

    try {
      final parsed = parseString(content: content);
      final unit = parsed.unit;

      for (final directive in unit.directives) {
        if (directive is PartDirective &&
            directive.uri.stringValue == zorphyPart) {
          hasZorphyPart = true;
        }
      }
    } catch (_) {
      // Fall back to string search if parsing fails
      hasZorphyPart =
          content.contains("part '$zorphyPart'") ||
          content.contains('part "$zorphyPart"');
    }

    final dir = p.dirname(filePath);
    final hasZorphyFile = File(p.join(dir, zorphyPart)).existsSync();

    if (!hasZorphyPart && !hasZorphyFile) {
      findings.add(
        ValidationFinding(
          message: "Missing part directive for '$zorphyPart'",
          severity: ValidationSeverity.error,
          filePath: filePath,
          fixSuggestion: "Add: part '$zorphyPart';",
        ),
      );
    }

    return findings;
  }

  /// Check that the Zorphy generated file (`.zorphy.dart`) exists and is not
  /// stale relative to the source file.
  ///
  /// `.g.dart` is NOT a Zorphy output (arrrrny/zorphy#1019): it belongs to
  /// source_gen's combining builder and the generators behind it, so this
  /// check neither requires it nor warns about its staleness.
  List<ValidationFinding> _checkGeneratedFiles(String sourcePath) {
    final findings = <ValidationFinding>[];
    final dir = p.dirname(sourcePath);
    final base = p.basenameWithoutExtension(sourcePath);
    final sourceFile = File(sourcePath);
    final sourceModTime = sourceFile.lastModifiedSync();

    final zorphyPath = p.join(dir, '$base.zorphy.dart');
    final zorphyFile = File(zorphyPath);

    if (!zorphyFile.existsSync()) {
      findings.add(
        ValidationFinding(
          message: "Generated file '$base.zorphy.dart' does not exist",
          severity: ValidationSeverity.error,
          filePath: sourcePath,
          fixSuggestion:
              'Run: dart run build_runner build --delete-conflicting-outputs',
        ),
      );
    } else {
      final zorphyMod = zorphyFile.lastModifiedSync();
      if (sourceModTime.isAfter(zorphyMod)) {
        findings.add(
          ValidationFinding(
            message:
                "'$base.zorphy.dart' is stale (source is newer than generated)",
            severity: ValidationSeverity.warning,
            filePath: sourcePath,
            fixSuggestion: 'Run: dart run build_runner build',
          ),
        );
      }
    }

    return findings;
  }
}
