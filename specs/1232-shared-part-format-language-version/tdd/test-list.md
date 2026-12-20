# Test list — the shared part is formatted at the consumer's language version

Feature: arrrrny/zorphy#1232. The builder formats the assembled colocated part
with the language version the consumer's own `dart format` resolves from its
package config. `dart_style` language-versions its style (e.g.
`useSoftOverflow` at >= 3.13), so formatting at the latest version writes bytes
an older consumer re-wraps.

| # | Behavior | Test | State |
|---|---|---|---|
| 1 | A real package config at language version 3.11 with an over-long `expected:` literal in a colocated part yields bytes that are a 3.11 fixed point through the actual builder path | `test/emission/shared_part_builder_format_test.dart` | DONE |
| 2 | The language version lookup resolves a build asset (`package:` / `asset:` uri) by package name, and an unknown package to null | `test/shared_part_builder_test.dart` | DONE |
