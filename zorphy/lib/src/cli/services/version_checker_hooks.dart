/// Test seams for the version checker, kept OUT of the public CLI barrel.
///
/// [VersionChecker] is public API (`zorphy_cli.dart` exports it), so a mutable
/// static field on it is public API too — and a `@visibleForTesting` global in
/// a shipped surface is a leak, not a seam (issue #1113). The seam lives here,
/// in a `src/` library the barrel does not export; the test imports this file
/// directly.
library;

import 'dart:io';

/// Receives the real HTTP client once it is closed, on success and on error
/// alike, so the release of the socket is observable (a closed client refuses
/// further work with a `StateError`).
///
/// Process-global by design: the fetch is an instance method, but the observer
/// is a debugging aid for one test at a time. A test that assigns it MUST
/// reset it in `addTearDown` (`onClientClosed = null`), or the callback leaks
/// into every later test in the same isolate.
void Function(HttpClient client)? onClientClosed;
