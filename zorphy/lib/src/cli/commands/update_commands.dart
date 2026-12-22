/// The self-management command: `self-update`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';

import '../../version.dart';
import '../services/version_checker.dart';

/// `zorphy self-update` — check pub.dev and re-activate the CLI.
class SelfUpdateCommand extends Command<int> {
  final VersionChecker? checker;

  // Injectable output sink (stdout by default), matching the other commands.
  final StringSink out;

  SelfUpdateCommand({this.checker, StringSink? output})
    : out = output ?? stdout {
    argParser.addFlag(
      'check',
      abbr: 'c',
      negatable: false,
      help: 'Only check for updates, do not install',
    );
    argParser.addFlag('json', negatable: false, help: 'Output results as JSON');
  }

  @override
  String get name => 'self-update';

  @override
  String get description =>
      'Check for the latest zorphy version and update the CLI in place';

  @override
  Future<int> run() async {
    final checkOnly = argResults!['check'] as bool;
    final asJson = argResults!['json'] as bool;

    final resolvedChecker =
        checker ?? VersionChecker(currentVersion: packageVersion);

    // Reuse a single checkForUpdate result
    final checkResult = await resolvedChecker.checkForUpdate();

    if (asJson) {
      final output = <String, dynamic>{
        'currentVersion': checkResult.currentVersion,
        'latestVersion': checkResult.latestVersion,
        'updateAvailable': checkResult.updateAvailable,
        'message': checkResult.message,
      };
      if (!checkOnly && checkResult.updateAvailable) {
        final updateResult = await resolvedChecker.performUpdateAndVerify();
        output['update'] = {
          'success': updateResult.success,
          'message': updateResult.message,
          if (updateResult.newVersion != null)
            'newVersion': updateResult.newVersion,
        };
        if (!updateResult.success) {
          out.writeln(const JsonEncoder.withIndent('  ').convert(output));
          return 1;
        }
      }
      if (checkResult.latestVersion == null) {
        out.writeln(const JsonEncoder.withIndent('  ').convert(output));
        return 1;
      }
      out.writeln(const JsonEncoder.withIndent('  ').convert(output));
      return 0;
    }

    // Human-readable output
    out.writeln(checkResult);

    if (checkResult.latestVersion == null) {
      return 1;
    }

    if (checkOnly || !checkResult.updateAvailable) {
      if (checkOnly && checkResult.updateAvailable) {
        out.writeln('');
        out.writeln('Run without --check to perform the update.');
      }
      return 0;
    }

    out.writeln('');
    out.writeln('Updating...');
    final updateResult = await resolvedChecker.performUpdateAndVerify();
    out.writeln(updateResult);
    return updateResult.success ? 0 : 1;
  }
}
