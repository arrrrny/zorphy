import 'dart:io';

import 'package:test/test.dart';

/// Documentation-consistency gate for issue #366.
///
/// The v3 spec and task ledger must describe the architecture that ships —
/// zero-preset archetypes and one colocated `<library>.zorphy.dart` written as a
/// plain `build_to: source` output — and must NOT instruct an agent to emit the
/// superseded `.zorphy.part` / `LibrarySourceSink` / `enhanced-parts` / preset
/// design. The superseded design is retained only below a clearly labelled
/// "Superseded design" heading, which this gate strips before scanning the active
/// portion, so historical decision records are allowed while active guidance is
/// not.
///
/// This is a structural invariant (token presence/absence), not a prose golden:
/// it pins the contradictions the issue names without freezing the wording.

/// The repository root: this test runs with the `zorphy` package as cwd (the
/// documented `dart test` invocation) and the package sits directly under it.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

String _read(String relative) =>
    File('$_repoRoot/$relative').readAsStringSync();

/// The active portion of [text]: everything before the superseded-design marker.
///
/// The marker is the `## Superseded design` heading the spec carries. A file with
/// no such heading is treated as entirely active.
String _activePortion(String text) {
  final marker = text.indexOf('## Superseded design');
  return marker == -1 ? text : text.substring(0, marker);
}

/// Tokens that must never appear in active v3 guidance.
const _forbiddenInActive = <String>[
  '.zorphy.part',
  'LibrarySourceSink',
  'librarySourceSink',
  'enhanced-parts',
  'ZorphyPreset',
];

/// Tokens the active spec must reference so it documents the shipped shape.
const _requiredInSpec = <String>[
  'zorphySharedPartBuilder',
  '.zorphy.dart',
  'build_to: source',
];

void main() {
  group('v3 spec consistency (#366)', () {
    late String specActive;

    setUpAll(() {
      specActive = _activePortion(_read('specs/142-v3-0-0-refactor/spec.md'));
    });

    test('active spec names no superseded contract', () {
      for (final token in _forbiddenInActive) {
        expect(
          specActive,
          isNot(contains(token)),
          reason:
              'active spec must not instruct the superseded "$token" design; '
              'move it under the "## Superseded design" heading',
        );
      }
    });

    test('active spec documents the shipped builder', () {
      for (final token in _requiredInSpec) {
        expect(
          specActive,
          contains(token),
          reason: 'active spec must reference the shipped "$token" contract',
        );
      }
    });

    test('spec status is no longer the pre-merge draft', () {
      expect(
        specActive,
        isNot(contains('Draft (pre-merge of #160)')),
        reason: 'the spec must describe the implemented architecture',
      );
    });
  });

  group('v3 task ledger consistency (#366)', () {
    late String tasks;

    setUpAll(() {
      tasks = _read('specs/142-v3-0-0-refactor/tasks.md');
    });

    test('no unchecked task instructs a superseded contract', () {
      // Only OPEN (`- [ ]`) tasks are active work. Shipped (`- [x]`) and
      // superseded (`- [~]`) lines may name the rejected design as history.
      final openLines = tasks
          .split('\n')
          .where((line) => line.trimLeft().startsWith('- [ ]'))
          .toList();
      for (final line in openLines) {
        for (final token in _forbiddenInActive) {
          expect(
            line,
            isNot(contains(token)),
            reason:
                'open task must not instruct the superseded "$token" design: '
                '$line',
          );
        }
      }
    });

    test('ledger uses the legend states and links open work to an issue', () {
      // A checklist entry may WRAP: the description sits on the task line and
      // its issue link on a continuation line. Assemble each entry first, so a
      // wrapped link is accepted while an entry with no issue is still
      // rejected.
      final entries = <String>[];
      var entry = <String>[];
      for (final raw in tasks.split('\n')) {
        final line = raw.trimLeft();
        if (RegExp(r'^- \[[ x~]\]').hasMatch(line)) {
          if (entry.isNotEmpty) entries.add(entry.join(' '));
          entry = [line];
        } else if (line.isEmpty) {
          if (entry.isNotEmpty) entries.add(entry.join(' '));
          entry = [];
        } else if (entry.isNotEmpty) {
          entry.add(line);
        }
      }
      if (entry.isNotEmpty) entries.add(entry.join(' '));

      expect(entries, isNotEmpty, reason: 'the ledger lists tasks');
      expect(tasks, contains('- [x]'), reason: 'shipped work is marked [x]');
      expect(tasks, contains('- [~]'), reason: 'superseded work is marked [~]');
      // Open work is optional: the ledger is as-built, and once every residual
      // item ships there is none. An open item is only legal as real residual
      // work, so it must name the live issue that owns it.
      final open = entries.where((e) => e.startsWith('- [ ]'));
      for (final e in open) {
        expect(
          e,
          matches(RegExp(r'#\d+')),
          reason: 'open work must link its live issue: $e',
        );
      }
    });
  });
}
