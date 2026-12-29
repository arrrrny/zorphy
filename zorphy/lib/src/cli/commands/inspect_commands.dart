/// The inspection commands: `list`, `validate` and `doctor`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../models/doctor_result.dart';
import '../models/validation_result.dart';
import '../services/doctor_service.dart';
import '../services/project_validator.dart';

/// `zorphy list` — list every Zorphy declaration under a directory.
class ListCommand extends Command<int> {
  @override
  String get name => 'list';

  @override
  String get description => 'List all Zorphy entities';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  ListCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption('output', abbr: 'o', help: 'Directory to search');
  }

  @override
  Future<int> run() async {
    final dir = argResults!['output'] as String? ?? 'lib/src/domain/entities';
    final entityDir = Directory(dir);

    if (!await entityDir.exists()) {
      out.writeln('No entities found. Directory does not exist: $dir');
      return 0;
    }

    const archetypes = {
      'ZorphyEntity',
      'ZorphyValue',
      'ZorphyUnion',
      'ZorphyState',
      'ZorphyIntent',
    };
    final declarations = <(String, String)>[];
    await for (final entity in entityDir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File ||
          !entity.path.endsWith('.dart') ||
          entity.path.endsWith('.g.dart') ||
          entity.path.endsWith('.zorphy.dart') ||
          entity.path.endsWith('.freezed.dart')) {
        continue;
      }
      final parsed = parseString(
        content: await entity.readAsString(),
        throwIfDiagnostics: false,
      );
      for (final declaration in parsed.unit.declarations) {
        // Align with the MCP `list_entities`: enums are listed too, and an
        // import-prefixed annotation (`@z.ZorphyEntity`) is recognized like
        // the unprefixed one (the raw name is `z.ZorphyEntity`).
        if (declaration is EnumDeclaration) {
          declarations.add((declaration.namePart.typeName.lexeme, 'enum'));
          continue;
        }
        if (declaration is! ClassDeclaration) continue;
        for (final annotation in declaration.metadata) {
          final rawName = annotation.name.name;
          final simpleName = rawName.contains('.')
              ? rawName.substring(rawName.lastIndexOf('.') + 1)
              : rawName;
          if (archetypes.contains(simpleName)) {
            declarations.add((
              declaration.namePart.typeName.lexeme.replaceAll(r'$', ''),
              annotation.toSource(),
            ));
          }
        }
      }
    }
    declarations.sort((a, b) => a.$1.compareTo(b.$1));

    out.writeln('Zorphy v3 declarations in $dir:');
    out.writeln('');
    for (final (name, annotation) in declarations) {
      out.writeln('  $name — $annotation');
    }
    return 0;
  }
}

/// `zorphy validate` — check a project for common issues.
class ValidateCommand extends Command<int> {
  @override
  String get name => 'validate';

  @override
  String get description =>
      'Validate a Zorphy project for common issues (missing generated files, stale output, missing part directives)';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  ValidateCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption(
      'dir',
      abbr: 'd',
      help: 'Project directory to validate (default: current directory)',
    );
    argParser.addMultiOption(
      'source',
      help: 'Additional source directories to scan (default: lib)',
    );
    argParser.addFlag('json', negatable: false, help: 'Output results as JSON');
  }

  @override
  Future<int> run() async {
    final dir = argResults!['dir'] as String? ?? Directory.current.path;
    final extraSources = (argResults!['source'] as List<String>?) ?? [];
    final sourceDirs = ['lib', ...extraSources.where((s) => s != 'lib')];
    final asJson = argResults!['json'] as bool;

    final projectDir = Directory(dir);
    if (!projectDir.existsSync()) {
      if (asJson) {
        final errorOutput = {
          'directory': dir,
          'filesScanned': 0,
          'errorCount': 1,
          'warningCount': 0,
          'infoCount': 0,
          'findings': [
            {
              'message': 'Directory not found: $dir',
              'severity': 'error',
              'filePath': dir,
            },
          ],
        };
        out.writeln(const JsonEncoder.withIndent('  ').convert(errorOutput));
      } else {
        err.writeln('Error: Directory not found: $dir');
      }
      return 1;
    }

    final validator = ProjectValidator(projectDir: dir, sourceDirs: sourceDirs);
    final result = validator.validate();

    if (asJson) {
      _printJsonResult(result);
    } else {
      out.writeln(result);
    }

    return result.hasErrors ? 1 : 0;
  }

  void _printJsonResult(ValidationResult result) {
    final findingsJson = result.findings
        .map(
          (f) => {
            'message': f.message,
            'severity': f.severity.name,
            if (f.filePath != null) 'filePath': f.filePath,
            if (f.lineNumber != null) 'lineNumber': f.lineNumber,
            if (f.fixSuggestion != null) 'fixSuggestion': f.fixSuggestion,
          },
        )
        .toList();

    final output = {
      'directory': result.validatedDir,
      'filesScanned': result.filesScanned,
      'errorCount': result.errorCount,
      'warningCount': result.warningCount,
      'infoCount': result.infoCount,
      'findings': findingsJson,
    };

    out.writeln(const JsonEncoder.withIndent('  ').convert(output));
  }
}

/// `zorphy doctor` — diagnose and fix stale/corrupt generated parts.
class DoctorCommand extends Command<int> {
  @override
  String get name => 'doctor';

  @override
  String get description =>
      'Diagnose and fix stale/corrupt generated .zorphy.dart files by deleting them and regenerating cleanly';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  DoctorCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption(
      'dir',
      abbr: 'd',
      help: 'Project directory (default: current directory)',
    );
    argParser.addMultiOption(
      'source',
      help: 'Additional source directories to scan (default: lib)',
    );
    argParser.addFlag(
      'dry-run',
      negatable: false,
      help: 'Preview files to delete without making changes',
    );
    argParser.addFlag('json', negatable: false, help: 'Output results as JSON');
  }

  @override
  Future<int> run() async {
    final dir = argResults!['dir'] as String? ?? Directory.current.path;
    final extraSources = (argResults!['source'] as List<String>?) ?? [];
    final sourceDirs = ['lib', ...extraSources.where((s) => s != 'lib')];
    final dryRun = argResults!['dry-run'] as bool;
    final asJson = argResults!['json'] as bool;

    final projectDir = Directory(dir);
    if (!projectDir.existsSync()) {
      if (asJson) {
        final errorOutput = {
          'projectDir': dir,
          'dryRun': dryRun,
          'deletedCount': 0,
          'deletedFiles': <String>[],
          'regeneratedCount': 0,
          'remainingInvalidTypeFiles': <String>[],
          'health': 'unhealthy',
          'error': 'Directory not found: $dir',
        };
        out.writeln(const JsonEncoder.withIndent('  ').convert(errorOutput));
      } else {
        err.writeln('Error: Directory not found: $dir');
      }
      return 1;
    }

    final service = DoctorService(
      projectDir: dir,
      sourceDirs: sourceDirs,
      log: asJson ? err.writeln : out.writeln,
    );
    final result = await service.run(dryRun: dryRun);

    if (asJson) {
      out.writeln(const JsonEncoder.withIndent('  ').convert(result.toJson()));
    } else {
      out.writeln(result);
    }

    return result.health == DoctorHealth.unhealthy ? 1 : 0;
  }
}
