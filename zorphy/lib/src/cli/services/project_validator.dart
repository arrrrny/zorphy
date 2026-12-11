/// Project validation service for zorphy.
///
/// Scans a Dart project for common Zorphy-related issues:
/// - Missing generated files (.zorphy.dart, .g.dart)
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

  /// Verify that a source file annotated with @Zorphy has a part directive for
  /// one of its expected generated outputs.
  ///
  /// `zorphy create` emits `part '<name>.g.dart';` and the builder writes that
  /// file; the colocated shared-part flow instead writes `<name>.zorphy.dart`.
  /// Both spellings are valid (issue #979), so the check accepts either and
  /// only complains when neither part is declared AND neither file exists.
  List<ValidationFinding> _checkPartDirectives(
    String filePath,
    String content,
  ) {
    final findings = <ValidationFinding>[];
    final base = p.basenameWithoutExtension(filePath);
    final zorphyPart = "$base.zorphy.dart";
    final gPart = "$base.g.dart";

    bool hasZorphyPart = false;
    bool hasGPart = false;

    try {
      final parsed = parseString(content: content);
      final unit = parsed.unit;

      for (final directive in unit.directives) {
        if (directive is PartDirective) {
          final uri = directive.uri.stringValue;
          if (uri == zorphyPart) {
            hasZorphyPart = true;
          } else if (uri == gPart) {
            hasGPart = true;
          }
        }
      }
    } catch (_) {
      // Fall back to string search if parsing fails
      hasZorphyPart =
          content.contains("part '$zorphyPart'") ||
          content.contains('part "$zorphyPart"');
      hasGPart =
          content.contains("part '$gPart'") ||
          content.contains('part "$gPart"');
    }

    final dir = p.dirname(filePath);
    final hasZorphyFile = File(p.join(dir, zorphyPart)).existsSync();
    final hasGFile = File(p.join(dir, gPart)).existsSync();

    if (!hasZorphyPart && !hasGPart && !hasZorphyFile && !hasGFile) {
      findings.add(
        ValidationFinding(
          message: "Missing part directive for '$zorphyPart' or '$gPart'",
          severity: ValidationSeverity.error,
          filePath: filePath,
          fixSuggestion: "Add: part '$gPart'; or part '$zorphyPart';",
        ),
      );
    }

    return findings;
  }

  /// Check that generated files (.zorphy.dart and .g.dart) exist and are
  /// not stale relative to the source file.
  ///
  /// The two names are two spellings of the same generated output (issue
  /// #979): a source whose `.g.dart` exists is not reported as missing its
  /// `.zorphy.dart`, and the reverse. Only a source with NEITHER output is
  /// reported, and then for both, so the message still names everything the
  /// build should have produced.
  List<ValidationFinding> _checkGeneratedFiles(String sourcePath) {
    final findings = <ValidationFinding>[];
    final dir = p.dirname(sourcePath);
    final base = p.basenameWithoutExtension(sourcePath);
    final sourceFile = File(sourcePath);
    final sourceModTime = sourceFile.lastModifiedSync();

    final zorphyPath = p.join(dir, '$base.zorphy.dart');
    final zorphyFile = File(zorphyPath);
    final gPath = p.join(dir, '$base.g.dart');
    final gFile = File(gPath);
    final hasZorphyFile = zorphyFile.existsSync();
    final hasGFile = gFile.existsSync();
    final hasAnyGenerated = hasZorphyFile || hasGFile;

    // Check .zorphy.dart
    if (!hasZorphyFile) {
      if (!hasAnyGenerated) {
        findings.add(
          ValidationFinding(
            message: "Generated file '$base.zorphy.dart' does not exist",
            severity: ValidationSeverity.error,
            filePath: sourcePath,
            fixSuggestion:
                'Run: dart run build_runner build --delete-conflicting-outputs',
          ),
        );
      }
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

    // Check .g.dart
    if (!hasGFile) {
      if (!hasAnyGenerated) {
        findings.add(
          ValidationFinding(
            message: "Generated file '$base.g.dart' does not exist",
            severity: ValidationSeverity.error,
            filePath: sourcePath,
            fixSuggestion:
                'Run: dart run build_runner build --delete-conflicting-outputs',
          ),
        );
      }
    } else {
      final gMod = gFile.lastModifiedSync();
      if (sourceModTime.isAfter(gMod)) {
        findings.add(
          ValidationFinding(
            message: "'$base.g.dart' is stale (source is newer than generated)",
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
