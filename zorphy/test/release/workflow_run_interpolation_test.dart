import 'dart:io';

import 'package:test/test.dart';

/// `.github/workflows/*` must not interpolate `github.base_ref` or
/// `github.event.before` directly inside a `run:` block (issue #1570).
///
/// Either value interpolated straight into a `run:` script is a shell-injection
/// vector on a crafted branch name / before-SHA: GitHub substitutes the
/// expression before the shell sees the script, so metacharacters in the value
/// are interpreted as shell syntax. The fix binds the values under the job's
/// `env:` (`BASE_REF` / `BEFORE_SHA`) and references `"$BASE_REF"` /
/// `"$BEFORE_SHA"` in `run:`. This suite pins the acceptance criterion — zero
/// direct interpolations inside any `run:` block, in any workflow file — and
/// proves the scanner is not vacuous with a negative control (the issue's exact
/// offending lines, in both the plain and sequence-dash run shapes, are
/// flagged) and a positive control (env bindings, shell-variable refs and
/// unrelated expressions are not flagged).
///
/// The scanner runs against the real workflow files (the real boundary) and
/// against synthetic snippets carrying the issue's exact defect shape, so a
/// scanner that matched nothing — or everything — cannot pass this suite.

/// Repository root: walked up from the cwd (the `zorphy` package dir when the
/// suite runs under CI) to the directory carrying `.github/workflows`.
Directory _repoRoot() {
  var dir = Directory.current;
  while (true) {
    if (Directory('${dir.path}/.github/workflows').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      fail('no .github/workflows above ${Directory.current.path}');
    }
    dir = parent;
  }
}

/// Direct `github.base_ref` / `github.event.before` interpolation, any inner
/// spacing. `$BASE_REF`-style shell references deliberately do not match.
final RegExp _directInterpolation = RegExp(
  r'\$\{\{\s*github\.(base_ref|event\.before)\s*\}\}',
);

/// A `run:` mapping key, optionally after a sequence dash (`- run:`), with its
/// leading indent and the optional dash captured so the block indent is the
/// column the `run` key actually sits on.
final RegExp _runKey = RegExp(r'^([ \t]*)((?:-[ \t]*)?)run[ \t]*:[ \t]*(.*)$');

int _indent(String line) {
  var i = 0;
  while (i < line.length && (line[i] == ' ' || line[i] == '\t')) {
    i++;
  }
  return i;
}

/// Lines of [content] that sit inside a `run:` block and carry a direct
/// `github.base_ref` / `github.event.before` interpolation.
List<String> _runBlockInterpolations(String content) {
  final out = <String>[];
  var inBlock = false;
  var blockIndent = -1;
  for (final raw in content.split('\n')) {
    final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    if (inBlock) {
      if (line.trim().isEmpty) continue; // a blank line stays inside the block
      if (_indent(line) > blockIndent) {
        if (_directInterpolation.hasMatch(line)) out.add(line);
        continue;
      }
      inBlock = false; // dedent ends the block; re-check this line below
    }
    final m = _runKey.firstMatch(line);
    if (m == null) continue;
    final value = m.group(3)!.trim();
    final keyIndent = m.group(1)!.length + m.group(2)!.length;
    if (value.startsWith('|') || value.startsWith('>')) {
      inBlock = true;
      blockIndent = keyIndent;
      // Defensive: the indicator must stand alone on the line, but flag any
      // trailing content anyway.
      final rest = value.substring(1).replaceFirst(RegExp(r'^[-+0-9]*'), '');
      if (_directInterpolation.hasMatch(rest)) out.add(line);
    } else if (_directInterpolation.hasMatch(value)) {
      out.add(line);
    }
  }
  return out;
}

List<File> _workflowFiles() =>
    Directory('${_repoRoot().path}/.github/workflows')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

void main() {
  test('acceptance #1570: no direct base_ref/event.before interpolation in any run: block', () {
    final workflows = _workflowFiles();
    expect(workflows, isNotEmpty, reason: 'no workflow files found');

    final violations = <String>[
      for (final w in workflows)
        for (final line in _runBlockInterpolations(w.readAsStringSync()))
          '${w.uri.pathSegments.last}: $line',
    ];
    final header =
        r'a direct ${{ github.base_ref }} / ${{ github.event.before }} '
        r'interpolation inside a run: block is a shell-injection vector; bind '
        r'the value under env: and reference the bound variable in run:';
    expect(violations, isEmpty, reason: '$header\n${violations.join('\n')}');
  });

  test(
    'scanner negative control: flags the exact offending lines from the report',
    () {
      // The literal shapes from ci.yaml:146/166 (inline run, own line) and
      // ci.yaml:211-212 / dart.yml:46 (block-scalar run, own line), plus the
      // sequence-dash form `- run:` some workflows use.
      const inline = r'''steps:
  - name: gate
    run: bash gate.sh --base "origin/${{ github.base_ref }}"
''';
      const block = r'''steps:
  - name: gate
    run: |
      before="${{ github.event.before }}"
''';
      const dashed = r'''steps:
  - run: echo "${{ github.base_ref }}"
''';
      expect(
        _runBlockInterpolations(inline),
        isNotEmpty,
        reason: 'scanner missed the inline run shape',
      );
      expect(
        _runBlockInterpolations(block),
        isNotEmpty,
        reason: 'scanner missed the block-scalar run shape',
      );
      expect(
        _runBlockInterpolations(dashed),
        isNotEmpty,
        reason: 'scanner missed the sequence-dash run shape',
      );
    },
  );

  test('scanner positive control: env bindings, shell-variable refs and other expressions pass', () {
    const ok = r'''env:
  BASE_REF: ${{ github.base_ref }}
  BEFORE_SHA: ${{ github.event.before }}
jobs:
  gate:
    steps:
      - name: gate
        run: bash gate.sh --base "origin/$BASE_REF" --before "$BEFORE_SHA"
      - name: sha
        run: echo "${{ github.sha }}"
''';
    expect(
      _runBlockInterpolations(ok),
      isEmpty,
      reason:
          'scanner over-flagged env bindings, shell-variable refs or '
          'unrelated expressions',
    );
  });

  test(
    'prescribed implementation #1570: both workflow files bind via env:',
    () {
      final ci = File('${_repoRoot().path}/.github/workflows/ci.yaml')
          .readAsStringSync();
      final dart = File('${_repoRoot().path}/.github/workflows/dart.yml')
          .readAsStringSync();
      // An env mapping entry that is exactly the direct interpolation, e.g.
      // `      BASE_REF: ${{ github.base_ref }}`.
      final envBinding = RegExp(
        r'^[ \t]*[A-Za-z_][A-Za-z0-9_]*:[ \t]*'
        r'\$\{\{[ \t]*github\.(base_ref|event\.before)[ \t]*\}\}[ \t]*$',
        multiLine: true,
      );
      expect(
        envBinding.allMatches(ci).any((m) => m.group(1) == 'base_ref'),
        isTrue,
        reason: 'ci.yaml does not bind github.base_ref under env:',
      );
      expect(
        envBinding.allMatches(dart).any((m) => m.group(1) == 'event.before'),
        isTrue,
        reason: 'dart.yml does not bind github.event.before under env:',
      );
    },
  );
}
