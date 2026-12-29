/// pubspec dependency and YAML helpers.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

extension _ProjectValidatorPubspec on ProjectValidator {
  /// Check that zorphy and zorphy_annotation are in pubspec.yaml.
  ///
  /// Accepts packages declared in EITHER `dependencies` OR
  /// `dev_dependencies` (issue #979: the generator is dev-time, so
  /// `dev_dependencies` is correct).
  ///
  /// Parses pubspec.yaml with `package:yaml` (already a runtime dependency of
  /// this package) instead of hand-rolled line scanning: a column-0 `#`
  /// comment inside `dependencies:`/`dev_dependencies:` must not truncate the
  /// section and hide a key that is really declared (issue #1453).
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

    Map<String, dynamic>? dependencies;
    Map<String, dynamic>? devDependencies;
    try {
      final root = loadYaml(pubspecFile.readAsStringSync());
      if (root is! Map) {
        findings.add(
          ValidationFinding(
            message: 'pubspec.yaml is not a YAML mapping',
            severity: ValidationSeverity.error,
            filePath: pubspecPath,
          ),
        );
        return findings;
      }
      final rawDependencies = root['dependencies'];
      final rawDevDependencies = root['dev_dependencies'];
      if (rawDependencies is Map) {
        dependencies = rawDependencies.cast<String, dynamic>();
      }
      if (rawDevDependencies is Map) {
        devDependencies = rawDevDependencies.cast<String, dynamic>();
      }
    } on FileSystemException catch (e) {
      findings.add(
        ValidationFinding(
          message: 'Failed to read pubspec.yaml: $e',
          severity: ValidationSeverity.error,
          filePath: pubspecPath,
        ),
      );
      return findings;
    } on YamlException catch (e) {
      findings.add(
        ValidationFinding(
          message: 'Failed to parse pubspec.yaml: $e',
          severity: ValidationSeverity.error,
          filePath: pubspecPath,
        ),
      );
      return findings;
    }

    if (dependencies == null && devDependencies == null) {
      findings.add(
        ValidationFinding(
          message: 'No dependencies section found in pubspec.yaml',
          severity: ValidationSeverity.error,
          filePath: pubspecPath,
        ),
      );
      return findings;
    }

    // Check zorphy (either section)
    if (!_hasKey(dependencies, 'zorphy') &&
        !_hasKey(devDependencies, 'zorphy')) {
      findings.add(
        ValidationFinding(
          message: "'zorphy' not found in dependencies or dev_dependencies",
          severity: ValidationSeverity.error,
          filePath: pubspecPath,
          fixSuggestion:
              "Add 'zorphy' to dependencies or dev_dependencies in pubspec.yaml",
        ),
      );
    }

    // Check zorphy_annotation (either section)
    if (!_hasKey(dependencies, 'zorphy_annotation') &&
        !_hasKey(devDependencies, 'zorphy_annotation')) {
      findings.add(
        ValidationFinding(
          message:
              "'zorphy_annotation' not found in dependencies or dev_dependencies",
          severity: ValidationSeverity.error,
          filePath: pubspecPath,
          fixSuggestion:
              "Add 'zorphy_annotation' to dependencies or dev_dependencies in pubspec.yaml",
        ),
      );
    }

    // Check build_runner in dev_dependencies
    if (!_hasKey(devDependencies, 'build_runner')) {
      findings.add(
        ValidationFinding(
          message:
              "'build_runner' not found in dev_dependencies (required for code generation)",
          severity: ValidationSeverity.warning,
          filePath: pubspecPath,
          fixSuggestion: 'Add dev dependency: dart pub add dev:build_runner',
        ),
      );
    }

    return findings;
  }

  /// Whether [map] declares [key]; `null` when the section is absent, so a
  /// missing section reads as "not declared" rather than throwing.
  bool _hasKey(Map<String, dynamic>? map, String key) =>
      map?.containsKey(key) ?? false;
}