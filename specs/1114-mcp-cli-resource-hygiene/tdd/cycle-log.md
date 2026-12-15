# TDD Cycle Log — Issue #1114 (stdio/process lifecycle and swallowed exceptions)

Append-only evidence for the `fix/issue-1114` change across
`zorphy/lib/src/mcp/zorphy_mcp_server.dart`, `zorphy/bin/zorphy_cli.dart`,
`zorphy/lib/src/cli/services/{field_normalizer,doctor_service}.dart` and
`zorphy/lib/src/parser/hierarchy_resolver{,/node_reader,/node_reader_types,/resolver_type_helpers}.dart`.

The defect: the MCP stdio loop dropped its `stdin` subscription (an
undecodable byte escaped as an unhandled async error and crashed the server
with 255), `_build` ran build_runner with no timeout and did not await its
stream drains, the CLI left the build/watch child running when the CLI got a
signal, and several empty/`on Object` catches swallowed real failures.

---

## Cycle 1 — RED: the stdio loop crashes on a broken stdin stream

**Test-first step.** `test/mcp/zorphy_mcp_server_test.dart` gained a test that
feeds the spawned server invalid UTF-8 on stdin and expects a clean exit.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/mcp/zorphy_mcp_server_test.dart -N "stdin decoding error"`
  → `00:09 +0 -1: Some tests failed.` — `Expected: <0>` / `Actual: <255>`; the
  server died with `Unhandled exception: FormatException: Invalid UTF-8 byte`.

**GREEN step.** `main` keeps the subscription, handles `onError` (log to
stderr) and `onDone`, drains the request queue, then awaits the done future and
cancels the subscription.

## Cycle 2 — RED: internal error details leak into the JSON-RPC payload

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/mcp/zorphy_mcp_server_test.dart -N "internal dispatch failure"`
  → `00:10 +0 -1: Some tests failed.` — `Expected: 'Internal error'` /
  `Actual: 'Internal error: type 'List<dynamic>' is not a subtype of type
  'Map<String, dynamic>?' in type cast'`.

**GREEN step.** The `_processLine` catch keeps the full error and stack on
stderr and answers the client with the stable `Internal error` message.

## Cycle 3 — RED: the doctor response carries the whole host `Platform.version`

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/mcp/zorphy_mcp_server_test.dart -N "doctor reports the Dart SDK"`
  → `00:09 +0 -1: Some tests failed.` — the `Dart:` line differed from the SDK
  version: actual value carried ` (stable) ... on "macos_arm64"`.

**GREEN step.** `_doctor` reports `Platform.version.split(' ').first`, the SDK
version alone.

## Cycle 4 — RED→GREEN: `_build` had no timeout and no stream-drain await

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/mcp/zorphy_mcp_server_test.dart -N "process helper"`
  → `00:00 +0 -1: Some tests failed.` — `Error: Method not found:
  'runProcessCapturingOutput'`.

**GREEN step.** The build runs through `runProcessCapturingOutput`, which
awaits both stream drains after the exit code and kills the child with
`SIGKILL` when a timeout elapses. GREEN: `00:02 +2: All tests passed!`.

## Cycle 5 — RED→GREEN: the CLI does not forward signals to build/watch children

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/cli/signal_forwarding_test.dart`
  → `00:00 +0 -1: Some tests failed.` — `Error: Method not found:
  'awaitWithSignalForwarding'`.

**GREEN step.** `awaitWithSignalForwarding` subscribes to SIGINT/SIGTERM and
forwards each to the child, cancelling the subscriptions before returning;
`_BuildCommand` and `_WatchCommand` await it, and a signal-killed child maps
to the shell convention (`128 + N`).

## Cycle 6 — RED: the doctor's unreadable-file skip is silent

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/runtime/doctor_service_test.dart`
  → `00:00 +0 -1: Some tests failed.` — `Error: No named parameter with the
  name 'log'.`

**GREEN step.** `DoctorService` takes an optional `log` sink; the read and
delete failures are reported through it instead of an empty catch. GREEN:
`00:00 +27: All tests passed!` for
`test/runtime/doctor_service_test.dart test/cli/services/field_normalizer_test.dart`.

## Cycle 7 — RED: an unreadable referenced entity file was swallowed

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/cli/services/field_normalizer_test.dart -N "unreadable"`
  → `00:00 +0 -1: Some tests failed.` — `Expected: false` / `Actual: <true>`
  (creation reported success although the referenced file could not be read).

**GREEN step.** `_determinePrefix` no longer wraps the read in an empty catch:
the `FileSystemException` reaches `EntityCreator`, which reports the failed
result with the OS error.

## Cycle 8 — the hierarchy resolver narrowed its catch

`node_reader.dart`, `node_reader_types.dart` and `resolver_type_helpers.dart`
caught `on Object` around `AnalysisSession.getParsedLibraryByElement`. In
analyzer 14 the expected failure is `AnalysisException` (its
`InconsistentAnalysisException` is a subtype), so the catches now name it and
an analyzer-API break propagates instead of being masked. The pairs
`test/parser/hierarchy_resolver/node_reader_types_test.dart` and
`resolver_type_helpers_test.dart` pin the behaviors those reads feed.

## Cycle 9 — RED→GREEN: the review-fixes round (#1124 review findings)

Four non-blocking findings from the PR review, fixed on the same branch.

### 9a. The output drains outlived the timeout

`runProcessCapturingOutput` bounded `process.exitCode` but awaited
`Future.wait([stdoutDone, stderrDone])` unbounded: a descendant that inherited
the pipes and outlived the child held the call open past the ceiling.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_test.dart -N "a descendant holding the pipes truncates the drain"`
  → `00:20 +0 -1: Some tests failed.` — `Expected: a value less than
  Duration:<0:00:18.000000>` / `Actual: Duration:<0:00:20.391710>` (the drain
  waited for the orphan).

**GREEN step.** Both drains run through `drainStreams()`, bounded by
`_drainGrace` (5s): a drain that misses the grace is truncated output, never a
hang. GREEN: `00:05 +1: All tests passed!`; the full MCP suite is `+22`.

### 9b. The doctor log dropped the OS error

`DoctorService` logged `error.message`, so a failed `readAsStringSync`/
`deleteSync` reported `Cannot open file` without the `OS Error: … errno = N`.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/runtime/doctor_service_test.dart -N "unreadable regenerated file"`
  → `00:00 +0 -1: Some tests failed.` — `Expected: contains 'Permission denied'`
  / `Actual: 'could not read /locked: Cannot open file'`.
- `cd zorphy && dart test -j 2 test/runtime/doctor_service_test.dart -N "cannot be deleted"`
  → `00:00 +0 -1: Some tests failed.` — `Expected: contains 'Operation not permitted'`
  / `Actual: 'could not delete /blocked: Cannot delete file'`.

**GREEN step.** Both log lines interpolate the whole `$error`, so the
`FileSystemException` string carries its path and `OSError`. GREEN:
`00:00 +19: All tests passed!` for `test/runtime/doctor_service_test.dart`.

### 9c. `finish()` discarded the queue future

`queue.whenComplete(...)` left the returned future unhandled: an error on the
queue (a stdout write throwing inside `_processLine`'s catch block) would have
escaped as an unhandled async error. The chain is now error-aware
(`then(onError:)` logging to stderr) before `whenComplete`, so the drain still
happens and the error is reported, not fatal. No observable test seam exists
for this path inside `main`; the full MCP suite (`+22`) covers the surrounding
shutdown behaviour.

### 9d. The resolver fixtures left their temp root behind

`node_reader_types_test.dart` and `resolver_type_helpers_test.dart` deleted the
per-run fixture but not the `test/.issue_1114_*_tmp` root. The teardown now
deletes the root too; after the resolver suites (`+4`) `ls -d test/.issue_1114_*`
answers `none`.
