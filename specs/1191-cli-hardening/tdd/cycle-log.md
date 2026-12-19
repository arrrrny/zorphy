# TDD Cycle Log — Issue #1200 (CLI hardening: streams, exit codes, `-v` scoping, record parsing, module split, VersionChecker)

Append-only evidence for the five findings of
https://github.com/arrrrny/zorphy/issues/1200. The package is the `zorphy/`
subdirectory of the monorepo; every command below runs with `zorphy/` as cwd.

## Cycle 1 — `_parseFields` splits Dart 3 record types and never rejects an unmatched delimiter

**RED evidence.** `dart test -j 2 test/cli/utils/field_parser_test.dart` → `00:00 +6 -8: Some tests failed.`

The new test imports `parseFieldList` from
`lib/src/cli/utils/field_parser.dart` (the extracted `_parseFields`) and pins
the desired behavior: a comma separates fields only outside `<>`, `()`, `[]`
and `{}`. Failure excerpts:

- `coords:(double, double)` → `Expected: ['coords:(double, double)']` / `Actual: ['coords:(double', 'double)']`
- `point:({double x, double y})` → `Expected: ['point:({double x, double y})']` / `Actual: ['point:({double x', 'double y})']`
- `cb:void Function(int, String),n:int` → `Actual: ['cb:void Function(int', 'String)', 'n:int']`
- `a:List<int` → `Expected: throws <Instance of 'FieldListFormatException'>` / `Actual: <Closure: () => List<String>>` (same for `(int, int`, `int>`, `List<int)`, `})`)

**GREEN step.** Replaced the angle-bracket counter with a delimiter stack
(`<`→`>`, `(`→`)`, `[`→`]`, `{`→`}`); a closing delimiter with an empty stack
or the wrong top throws `FieldListFormatException` naming the character and
the input, and a non-empty stack at end of input reports the expected closer.

**GREEN evidence.** `dart test -j 2 test/cli/utils/field_parser_test.dart` → `00:00 +14: All tests passed!`

## Cycle 2 — `VersionChecker` hand-rolls semver and spoofs a Chrome User-Agent

**RED evidence.** `dart test -j 2 test/cli/services/version_checker_test.dart` → `00:10 +46 -2: Some tests failed.`

Two failures, both pinning the issue's findings:

- the real HTTP path sent `Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.0`; expected `zorphy/1.0.0`
- the versions-list fallback classified `2.0.0+1` as a prerelease (`Actual: '1.0.0'`, expected `'2.0.0+1'`) — build metadata is not a prerelease under semver

**GREEN step.** `_isNewer` now compares `pub_semver` `Version`s via
`tryParseVersion` (`Version.parse`, tolerating the CLI's `v` prefix and
short forms such as `3.8` / `3.8-dev.1` by padding the numeric parts), and the
fallback buckets by `preRelease.isEmpty` instead of by string shape. The
`User-Agent` is `zorphy/$currentVersion`. Precedence is projected without the
build suffix because `pub_semver`'s own `compareTo` orders build metadata
(`3.0.0+2 > 3.0.0+1`) while semver §10 says it never orders two versions.

**GREEN evidence.** `dart test -j 2 test/cli/services/version_checker_test.dart` → `00:10 +48: All tests passed!`

## Cycle 3 — errors on stdout, exit code 1 for usage errors, `-v` hijacking subcommands

**RED evidence (default branch, `origin/master` at the cycle's start).** The
symptoms were reproduced from a detached worktree before the fix:

- `dart run bin/zorphy_cli.dart create --bogus` → exit `1`, the whole
  `Error: Could not find an option named "--bogus".` plus usage text on
  **stdout**, stderr empty.
- `dart run bin/zorphy_cli.dart create -v` → `Zorphy CLI version 3.9.6`, exit
  `0`: the global flag hijacked the subcommand before dispatch.
- `dart run bin/zorphy_cli.dart create --name Shape --field 'coords:(double, double),n:int'`
  → `Error: Invalid argument(s): Invalid field format: "double)"` (the record split
  of cycle 1).

**GREEN step.** The 11 subcommands moved from `bin/zorphy_cli.dart` into
`lib/src/cli/commands/` (`entity_commands.dart`, `build_commands.dart`,
`inspect_commands.dart`, `update_commands.dart`), the shared field splitter and
signal forwarding into `lib/src/cli/utils/`, and the dispatcher into
`lib/src/cli/runner.dart`; `bin/zorphy_cli.dart` is now 14 lines. Commands
return an exit code (`CommandRunner<int>`) instead of calling `exit()`.
`runZorphyCli` writes `UsageException`, `FieldListFormatException` and
`ArgumentError` to stderr with exit `2`, anything else with exit `1`, and
`wantsVersion` honors `-v`/`--version` only as a leading flag before any
subcommand and never after `--`.

**GREEN evidence.**

- `dart test -j 2 test/cli/runner_test.dart` → `00:42 +18: All tests passed!`
  (includes process-level assertions: a usage error → exit 2, `stdout` empty,
  message on `stderr`; a runtime error → exit 1 on `stderr`; `-v` → exit 0 on
  `stdout`, `stderr` empty)
- `dart test -j 2 test/cli/commands test/cli/utils test/cli/runner_test.dart` → `00:51 +66: All tests passed!`
- `dart test -j 2 test/cli/build_contract_test.dart test/cli/typed_exception_handling_test.dart test/self_update_test.dart test/validate_test.dart` → `00:18 +60: All tests passed!`
- `dart analyze bin/zorphy_cli.dart lib/src/cli test/cli` → `No issues found!`
