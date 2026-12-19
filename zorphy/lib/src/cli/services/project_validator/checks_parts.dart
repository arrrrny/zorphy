/// Part-directive and generated-file checks.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

extension _ProjectValidatorParts on ProjectValidator {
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
    } on ArgumentError catch (_) {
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
