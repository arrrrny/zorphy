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
import 'package:yaml/yaml.dart';

import '../models/validation_result.dart';

part 'project_validator/checks_annotation.dart';
part 'project_validator/checks_prefix.dart';
part 'project_validator/checks_legacy_key.dart';
part 'project_validator/checks_indexes_helpers.dart';
part 'project_validator/checks_indexes.dart';
part 'project_validator/checks_pubspec.dart';
part 'project_validator/checks_parts.dart';

/// Runs all validation checks against a project directory and returns
/// an aggregated [ValidationResult].
class ProjectValidator {
  /// Root directory of the Dart project to validate.
  final String projectDir;

  /// Glob pattern for source directories to scan (relative to [projectDir]).
  final List<String> sourceDirs;

  ProjectValidator({required this.projectDir, List<String>? sourceDirs})
    : sourceDirs = sourceDirs ?? const ['lib'];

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

      // followLinks: false keeps a descendant link inside the tree from
      // sending the scan (and the findings' names and line numbers) outside.
      for (final file in dirEntity.listSync(
        recursive: true,
        followLinks: false,
      )) {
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
}
