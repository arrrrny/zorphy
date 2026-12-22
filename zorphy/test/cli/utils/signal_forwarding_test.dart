// Paired coverage for `zorphy/lib/src/cli/utils/signal_forwarding.dart`'s
// child-process lifecycle
// (issue #1114): `build` and `watch` run build_runner as a child, and a
// Ctrl-C / SIGTERM on the CLI must reach that child instead of orphaning it.
//
// The helper is driven with an injected signal stream so the test never
// signals the test runner itself.

import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';

import 'package:zorphy/src/cli/utils/signal_forwarding.dart';

void main() {
  group('awaitWithSignalForwarding', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('zorphy_signal_');
    });

    tearDown(() async {
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    Future<File> writeScript(String name, String body) async {
      final file = File('${tmp.path}/$name.dart');
      await file.writeAsString(body);
      return file;
    }

    test('returns the child exit code and cancels its subscriptions', () async {
      final script = await writeScript('quick', '''
import 'dart:io';

void main() {
  exit(4);
}
''');
      final process = await Process.start('dart', [script.path]);
      final signals = StreamController<ProcessSignal>();
      addTearDown(signals.close);

      final code = await awaitWithSignalForwarding(
        process,
        signalStreams: [signals.stream],
      ).timeout(const Duration(seconds: 120));

      expect(code, 4);
      expect(signals.hasListener, isFalse);
    });

    test('defaults to watching SIGINT and SIGTERM off Windows', () async {
      final script = await writeScript('quick_default', '''
import 'dart:io';

void main() {
  exit(3);
}
''');
      final process = await Process.start('dart', [script.path]);
      final code = await awaitWithSignalForwarding(process)
          .timeout(const Duration(seconds: 120));

      expect(code, 3);
    }, skip: Platform.isWindows);

    test('forwards the signal to the child and reaps it', () async {
      final script = await writeScript('sleeper', '''
import 'dart:io';

void main() {
  sleep(const Duration(seconds: 60));
}
''');
      final process = await Process.start('dart', [script.path]);
      final signals = StreamController<ProcessSignal>();
      addTearDown(signals.close);

      final exitCode = awaitWithSignalForwarding(
        process,
        signalStreams: [signals.stream],
      );
      signals.add(ProcessSignal.sigterm);

      expect(
        await exitCode.timeout(const Duration(seconds: 60)),
        isNot(0),
        reason: 'the child died from the forwarded signal',
      );
      expect(signals.hasListener, isFalse);
    });
  });
}
