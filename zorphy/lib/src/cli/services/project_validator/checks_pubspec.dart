/// pubspec dependency and YAML helpers.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

extension _ProjectValidatorPubspec on ProjectValidator {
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

}
