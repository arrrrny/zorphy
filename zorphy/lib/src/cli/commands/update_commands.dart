/// The self-management command: `self-update`.
library;

import 'dart:convert';

import 'package:args/command_runner.dart';

import '../../version.dart';
import '../services/version_checker.dart';

/// `zorphy self-update` — check pub.dev and re-activate the CLI.
class SelfUpdateCommand extends Command<int> {
  final VersionChecker? checker;

  SelfUpdateCommand({this.checker}) {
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
          print(const JsonEncoder.withIndent('  ').convert(output));
          return 1;
        }
      }
      if (checkResult.latestVersion == null) {
        print(const JsonEncoder.withIndent('  ').convert(output));
        return 1;
      }
      print(const JsonEncoder.withIndent('  ').convert(output));
      return 0;
    }

    // Human-readable output
    print(checkResult);

    if (checkResult.latestVersion == null) {
      return 1;
    }

    if (checkOnly || !checkResult.updateAvailable) {
      if (checkOnly && checkResult.updateAvailable) {
        print('');
        print('Run without --check to perform the update.');
      }
      return 0;
    }

    print('');
    print('Updating...');
    final updateResult = await resolvedChecker.performUpdateAndVerify();
    print(updateResult);
    return updateResult.success ? 0 : 1;
  }
}
