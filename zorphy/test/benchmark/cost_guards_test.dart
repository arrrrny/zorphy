// CI enforcement for the Chord v2 in-memory cost guards (ISSUE-018,
// arrrrny/zorphy#193; reliability #237; real-generated-code #234).
//
// #234 requires the guards to measure the REAL `build_runner`-generated v3
// classes, with generation as a prerequisite so a missing generated API fails
// loudly. This suite therefore does NOT import generated code itself (a fresh
// CI checkout has no generated `.zorphy.dart` part until the build runs); instead it
// drives the standalone benchmark as a subprocess:
//
//   * the benchmark launcher runs generation first (a missing/broken generator
//     exits non-zero — the loud build-time failure #234's acceptance names),
//   * then it spawns the generated-aware impl, which only COMPILES against real
//     generated output, so removing `diff` / `changeTo*` / `resolvePath` from
//     the generator makes the impl fail to compile (again loudly).
//
// The test asserts the whole chain exits 0 and prints the all-green banner, so
// a regression in any guard — or a missing generated surface — fails this
// build. It rides the existing `dart test` CI step: on a quiet CI runner the
// host is admitted, so this is the authoritative green/red measurement, and a
// RED (exit 1) still fails the suite.
//
// Three-valued semantics (#237): the benchmark exits 1 on RED and 2 on
// INCONCLUSIVE (host overloaded / too noisy); the release gate treats anything
// but exit 0 as NOT passing, so it can never close on an inconclusive result.
//
// Default-suite behaviour (#359): this wrapper runs inside the plain `dart test`
// step that lane agents and CI share. An INCONCLUSIVE verdict is ENVIRONMENTAL
// (a loaded shared host), not a code regression, so this wrapper SELF-SKIPS on
// it — a pre-probe skips an already-overloaded host before the expensive
// generation step, and an exit-2 result after the run skips too. A RED (1), a
// compile failure, or a timeout still FAILS the suite. The authoritative
// green/red measurement is this same `dart test` step on a quiet CI runner,
// where the host is admitted and a RED (exit 1) fails the suite.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../benchmark/cost_guards.dart';

/// The package root: the nearest ancestor of the current working directory (or
/// the test script's directory) that holds both a `pubspec.yaml` and the
/// `benchmark/` directory. `dart test` runs from the package root, but
/// `Platform.script` under the test runner does not point at this file, so the
/// root is discovered by walking up rather than assumed.
Directory _packageRoot() {
  final seeds = <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ];
  for (final seed in seeds) {
    var dir = seed;
    while (true) {
      final hasPubspec = File('${dir.path}/pubspec.yaml').existsSync();
      final hasBench = Directory('${dir.path}/benchmark').existsSync();
      if (hasPubspec && hasBench) return dir;
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  // A cwd that is neither the package root nor under it is a mis-invocation;
  // falling back to it hides the real problem behind a confusing `dart run`
  // "No such file" error. Fail here so the cause is self-explanatory.
  fail('could not locate zorphy package root from ${Directory.current}');
}

/// The captured result of [runWithDeadline].
final class RunResult {
  const RunResult(this.exitCode, this.stdout, this.stderr);

  final int exitCode;
  final String stdout;
  final String stderr;
}

/// Runs the benchmark launcher asynchronously, capturing both output streams,
/// and waits at most [deadline]. An asynchronous wait keeps the test isolate
/// responsive to its own timeout: `Process.runSync` would block that isolate
/// (and package:test's timer with it) until the subprocess exits. On expiry the
/// launcher AND the children it spawned (build_runner, the impl) are killed,
/// and a sentinel exit code of -1 is returned so the assertions below fail with
/// the captured output as their reason.
Future<RunResult> runWithDeadline(
  String executable,
  List<String> args, {
  required String cwd,
  required Duration deadline,
}) async {
  final process = await Process.start(executable, args, workingDirectory: cwd);
  final stdout = StringBuffer();
  final stderr = StringBuffer();
  final stdoutSub = process.stdout.transform(utf8.decoder).listen(stdout.write);
  final stderrSub = process.stderr.transform(utf8.decoder).listen(stderr.write);
  final stdoutDone = stdoutSub.asFuture<void>();
  final stderrDone = stderrSub.asFuture<void>();

  final exitCode = await process.exitCode.timeout(
    deadline,
    onTimeout: () async {
      await _killProcessTree(process.pid);
      return -1;
    },
  );
  // The launcher's children inherit its stdio, so a descendant that outlives
  // the launcher keeps these pipes open. Bound the wait and drop our
  // subscriptions on expiry: output capture must never hang cleanup on an
  // inherited pipe held by an orphan.
  await Future.wait(<Future<void>>[stdoutDone, stderrDone]).timeout(
    const Duration(seconds: 10),
    onTimeout: () async {
      await stdoutSub.cancel();
      await stderrSub.cancel();
      return <void>[];
    },
  );
  return RunResult(exitCode, stdout.toString(), stderr.toString());
}

/// Terminates [rootPid] and every descendant. The launcher spawns build_runner
/// and the impl as independent processes with inherited stdio, so killing it
/// alone would leave them running — and holding the test's output pipes — after
/// a timeout.
Future<void> _killProcessTree(int rootPid) async {
  if (Platform.isWindows) {
    await Process.run('taskkill', <String>['/PID', '$rootPid', '/T', '/F']);
    return;
  }
  // Freeze the launcher BEFORE snapshotting: it promotes the impl to a direct
  // child the moment build_runner exits, and a stopped process cannot spawn
  // that child between our snapshot and the kill below.
  try {
    Process.killPid(rootPid, ProcessSignal.sigstop);
  } on Object {
    // Already exited; the bounded stream wait handles any orphan it left.
  }

  // Bounded `ps` snapshots (never a filesystem walk), repeated until the
  // descendant set stops growing, so a child spawned just before the freeze
  // cannot escape the sweep.
  final doomed = <int>{rootPid};
  for (var pass = 0; pass < 3; pass++) {
    final snapshot = await Process.run('ps', <String>[
      '-ax',
      '-o',
      'pid=,ppid=',
    ]);
    final children = <int, List<int>>{};
    for (final line in (snapshot.stdout as String).split('\n')) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 2) continue;
      final pid = int.tryParse(parts[0]);
      final ppid = int.tryParse(parts[1]);
      if (pid == null || ppid == null) continue;
      children.putIfAbsent(ppid, () => <int>[]).add(pid);
    }
    final before = doomed.length;
    final pending = doomed.toList();
    while (pending.isNotEmpty) {
      final pid = pending.removeLast();
      for (final child in children[pid] ?? const <int>[]) {
        if (doomed.add(child)) pending.add(child);
      }
    }
    if (doomed.length == before) break;
  }

  // Kill descendants before the frozen launcher: killing the launcher first
  // would reparent its children and break the ppid links we just walked.
  for (final pid in doomed) {
    if (pid == rootPid) continue;
    try {
      Process.killPid(pid, ProcessSignal.sigkill);
    } on Object {
      // Already exited.
    }
  }
  try {
    Process.killPid(rootPid, ProcessSignal.sigkill);
  } on Object {
    // Already exited.
  }
}

/// The major version of the `analyzer` package resolved in [root], or `null`
/// when it cannot be determined.
///
/// The benchmark drives `build_runner`, and build_runner 2.17.x uses the
/// `AnalysisOptionsBuilder` API that only analyzer 14 defines — so under the
/// analyzer-13 compat leg (`analyzer: ^13.0.0`) build_runner fails to compile
/// and generation cannot run at all. That leg exists to prove the zorphy
/// LIBRARY resolves, analyzes and tests under analyzer 13 (`dart analyze lib`),
/// not to re-run codegen; the default `test` job and the analyzer-14 leg both
/// resolve analyzer 14 and exercise this benchmark in full.
Future<int?> _resolvedAnalyzerMajor(Directory root) async {
  final result = await Process.run(Platform.resolvedExecutable, <String>[
    'pub',
    'deps',
    '--style=compact',
  ], workingDirectory: root.path);
  if (result.exitCode != 0) return null;
  final match = RegExp(r'\banalyzer (\d+)\.').firstMatch('${result.stdout}');
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// The internal deadline for the benchmark subprocess (issue #1689).
///
/// It must outlast cold `build_runner` generation + measurement on a loaded
/// 2-core host: the old 4-minute deadline killed tijuana mid-generation under
/// load (`compiling builders/aot`, exit -1 TIMEOUT), and cold generation here
/// measures ~88s. 10 minutes clears the loaded cold case with margin.
const Duration benchmarkDeadline = Duration(minutes: 10);

/// The package:test timeout — deliberately ABOVE [benchmarkDeadline] so the
/// internal kill (which tears down the process tree and reports the captured
/// output) fires first, rather than package:test tearing down an isolate whose
/// children may still be alive.
const Duration testTimeout = Duration(minutes: 12);

void main() {
  group('Chord v2 cost guards (ISSUE-018 / #234)', () {
    test('the benchmark deadline clears cold generation under load (#1689)', () {
      // The reported defect: a 4-minute internal deadline killed the benchmark
      // during cold build_runner generation on a loaded host (exit -1 TIMEOUT).
      // The deadline must exceed cold generation under load with margin, and
      // the harness timeout must exceed it so the internal kill reports first.
      expect(
        benchmarkDeadline,
        greaterThanOrEqualTo(const Duration(minutes: 8)),
        reason:
            'the internal deadline must clear cold build_runner generation '
            'on a loaded 2-core host (tijuana was killed mid-generation by the '
            'old 4-minute deadline under load)',
      );
      expect(
        testTimeout,
        greaterThan(benchmarkDeadline),
        reason:
            'the harness timeout must exceed the internal deadline so the '
            'internal kill reports the captured output first',
      );
    });

    test('the generated-code benchmark passes all four guards (exit 0, green)', () async {
      final root = _packageRoot();
      final analyzerMajor = await _resolvedAnalyzerMajor(root);
      // CI mode: the authoritative measurement must be decisive — INCONCLUSIVE
      // and host-overload skips are LOCAL-host conveniences (#359). Under CI=true
      // they become failures so a dedicated non-skipping job can't be masked by
      // a skip (issue #1463 finding 10). The analyzer-14 skip stays: it is a
      // compat-leg guard, not an INCONCLUSIVE verdict.
      final ciMode = Platform.environment['CI'] == 'true';
      if (analyzerMajor != null && analyzerMajor < 14) {
        if (ciMode) {
          fail(
            'cost guards cannot run under analyzer-$analyzerMajor '
            '(build_runner 2.17.x requires analyzer 14+); a non-decisive '
            'skip is not acceptable under CI (#1597).',
          );
        }
        markTestSkipped(
          'build_runner 2.17.x requires analyzer 14+ (AnalysisOptionsBuilder); '
          'codegen cannot run under the analyzer-$analyzerMajor compat leg. '
          'The default test job and the analyzer-14 leg cover this benchmark.',
        );
        return;
      }

      // Self-skip under host overload (#359). The benchmark is three-valued by
      // design: an overloaded or too-noisy shared lane host makes it exit 2
      // (INCONCLUSIVE), which is an ENVIRONMENTAL verdict, not a code
      // regression. A default-suite wrapper that read that as a failure turned
      // a shared host's load into flaky redness agents re-ran trying to
      // characterize. Probe the SAME admission check the benchmark uses BEFORE
      // spawning the (expensive) build_runner subprocess: an overloaded host
      // skips here, invisibly, instead of burning a generation + measurement
      // only to report INCONCLUSIVE. The authoritative measurement is this
      // same `dart test` step on a quiet CI runner, where the host is admitted.
      final load = classifyLoad(
        loadAverage1m: readLoadAverage1m(),
        cpuCount: Platform.numberOfProcessors,
        maxLoadPerCore: maxLoadPerCoreFromEnv(),
      );
      if (!load.admitted && !ciMode) {
        markTestSkipped(
          'cost guards skipped under host overload (#359): ${load.detail}. '
          'This is environmental, not a code regression; the authoritative '
          'measurement is this same `dart test` step on a quiet CI runner.',
        );
        return;
      }

      final dart = Platform.resolvedExecutable;
      // The internal deadline is shorter than the test's timeout so a stalled
      // generation is killed and reported here, rather than leaving package:test
      // to tear down an isolate whose child processes are still alive.
      final result = await runWithDeadline(
        dart,
        <String>['run', 'benchmark/cost_guards_benchmark.dart'],
        cwd: root.path,
        deadline: benchmarkDeadline,
      );

      final out = '${result.stdout}\n${result.stderr}';
      // The benchmark's three-valued exit: a RED (1) or a compile/crash/timeout
      // failure fails the suite; an INCONCLUSIVE (2) — load that spiked after
      // the pre-probe, or a timing band too noisy to call — SKIPS rather than
      // reading as a red suite (#359). classifyBenchmarkExit is the single
      // source of that mapping, pinned in cost_guards_reliability_test.dart.
      switch (classifyBenchmarkExit(result.exitCode)) {
        case BenchmarkExitVerdict.inconclusive:
          if (ciMode) {
            fail(
              'cost guards INCONCLUSIVE under CI=true — the authoritative '
              'measurement must be decisive (host overloaded or too noisy to '
              "measure), not a silent skip (#359):\n$out",
            );
          }
          markTestSkipped(
            'cost guards INCONCLUSIVE on this host (#359) — environmental '
            '(host overloaded or too noisy to measure), not a code '
            'regression; the authoritative measurement is this same `dart '
            'test` step on a quiet CI runner.\n$out',
          );
        case BenchmarkExitVerdict.red:
          fail(
            'benchmark exited ${result.exitCode} (-1=TIMEOUT, 1=RED, '
            '2=INCONCLUSIVE; a compile failure here means a generated '
            'surface the guards name — diff / changeTo* / resolvePath / '
            'fromWire — is missing):\n$out',
          );
        case BenchmarkExitVerdict.green:
          expect(
            result.stdout,
            contains('ALL 4 COST GUARDS GREEN'),
            reason:
                'the benchmark must exercise generated output and pass all '
                'four guards:\n$out',
          );
      }
    }, timeout: Timeout(testTimeout));
  });
}
