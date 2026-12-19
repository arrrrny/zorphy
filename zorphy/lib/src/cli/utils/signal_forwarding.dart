/// Child-process lifecycle shared by the `build` and `watch` commands.
library;

import 'dart:io';

/// Runs [process] to completion while forwarding interrupt/terminate signals
/// to it, so a Ctrl-C or `kill` on the CLI never orphans the build_runner
/// child. [signalStreams] is injectable for tests; it defaults to watching
/// SIGINT + SIGTERM (unsupported on Windows, where the child inherits the
/// console instead).
///
/// Returns the child's exit code and cancels every subscription before
/// returning.
Future<int> awaitWithSignalForwarding(
  Process process, {
  List<Stream<ProcessSignal>>? signalStreams,
}) async {
  final streams =
      signalStreams ??
      [
        if (!Platform.isWindows) ProcessSignal.sigint.watch(),
        if (!Platform.isWindows) ProcessSignal.sigterm.watch(),
      ];
  final subscriptions = [
    for (final stream in streams) stream.listen(process.kill),
  ];
  try {
    return await process.exitCode;
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  }
}

/// The shell exit code for a child result: a child killed by signal N has a
/// negative code, which `exit` cannot take, so it maps to the conventional
/// `128 + N` (SIGTERM → 143, SIGINT → 130).
int shellExitCode(int code) => code < 0 ? 128 - code : code;
