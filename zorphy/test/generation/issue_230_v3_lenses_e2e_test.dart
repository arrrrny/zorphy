// E2E for issue #230: the v3 production builder must emit the typed lens
// registries and `resolvePath()` for generated entities, states and values, and
// the emitted surface must COMPILE and EXECUTE — not merely contain the right
// text.
//
// Before #230 `ArchetypeComposer` composed class shapes, codecs, patches, mocks
// and intents only, so a consumer's `Product.lenses.id` / `Product.resolvePath`
// were `undefined_getter` / `undefined_method` errors (the issue's reproduction).
//
// The source under test is the REAL build_runner output: `dart run build_runner
// build` inside example/, provisioned on demand by `provisionExampleFixture`
// (issue #287) so a fresh clone needs no manual build step. The part is a `part
// of` fragment, so — like the #223 compile probe — the `part of` directive is
// stripped and the annotation import prepended to make a standalone library.
//
// Execution runs under `dart compile exe` (AOT), so the resolver is exercised as
// the issue's AOT acceptance requires; the #193 O(depth) shape is asserted
// structurally by the test below, not against a wall clock.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/provision_example_fixture.dart';

void main() {
  late String body;

  setUpAll(() {
    body = provisionExampleFixture();
  });

  test(
    'the v3 part declares lens registries and resolvePath for every archetype',
    () {
      // The issue's exact reproduction names.
      for (final registry in const [
        'static const ProductLenses lenses = ProductLenses();',
        'static const ReadyStateLenses lenses = ReadyStateLenses();',
        'static const GreetingLenses lenses = GreetingLenses();',
      ]) {
        expect(body, contains(registry), reason: 'missing registry: $registry');
      }
      // The static resolver on a sealed root, a leaf, a state and a value.
      for (final className in const [
        'Product',
        'UiState',
        'ReadyState',
        'Greeting',
        'Event',
        'DeployEvent',
        'ProductUiState',
      ]) {
        expect(
          body,
          contains('static ZorphyLens<$className, Object?>? resolvePath('),
          reason: '$className must expose resolvePath',
        );
      }
      // Nested delegation hands the remainder to the nested type's resolver.
      expect(body, contains('EditDraft.resolvePath(remainder)'));
      expect(body, contains('.then(nested)'));
    },
  );

  test(
    'the generated resolver is structural: switch-based, no regex or mirrors',
    () {
      // Issue #1117: the latency ratio this replaces measured host load. What
      // it protected is the resolver's SHAPE (#193): one switch step per
      // segment, never a regex, a mirror, or a reflective field lookup. Scan
      // the resolver bodies alone: an unrelated entity's `RegExp`, or a
      // generated comment mentioning `reflect(`, says nothing about the
      // resolver.
      final resolver = _resolvePathBodies(body);
      expect(resolver, isNotEmpty, reason: 'no resolvePath body found');
      expect(
        RegExp(r'switch\s*\(\s*pointer\s*\)').hasMatch(resolver),
        isTrue,
        reason: 'resolvePath must dispatch on the pointer with a switch',
      );
      for (final banned in const [
        'RegExp(',
        'dart:mirrors',
        'MirrorSystem',
        'reflect(',
      ]) {
        expect(
          resolver,
          isNot(contains(banned)),
          reason: 'resolvePath must stay regex/mirror-free: found $banned',
        );
      }
    },
  );

  test('the generated surface compiles and executes', () {
    final probeParent = Directory('test/.issue_230_$pid')
      ..createSync(recursive: true);
    final probe = probeParent.createTempSync('issue_230_').absolute;
    addTearDown(() {
      if (probeParent.existsSync()) probeParent.deleteSync(recursive: true);
    });

    final annotationRoot = Directory.current.parent.uri
        .resolve('zorphy_annotation/')
        .toFilePath();

    File('${probe.path}/pubspec.yaml').writeAsStringSync(
      'name: issue_230_probe\n'
      'environment:\n'
      '  sdk: ">=3.11.0 <4.0.0"\n'
      'dependencies:\n'
      '  zorphy_annotation:\n'
      '    path: $annotationRoot\n',
    );
    Directory('${probe.path}/lib').createSync();
    Directory('${probe.path}/bin').createSync();
    File('${probe.path}/lib/generated.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n$body",
    );
    File('${probe.path}/bin/main.dart').writeAsStringSync(_mainSource);

    final pubGet = Process.runSync('dart', [
      'pub',
      'get',
    ], workingDirectory: probe.path);
    expect(
      pubGet.exitCode,
      0,
      reason: 'dart pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}',
    );

    final analyze = Process.runSync('dart', [
      'analyze',
      '--no-fatal-warnings',
      'lib/generated.dart',
    ], workingDirectory: probe.path);
    expect(
      analyze.exitCode,
      0,
      reason:
          'generated part does not compile:\n'
          '${analyze.stdout}\n${analyze.stderr}',
    );

    // AOT: the resolver must run as a compiled executable (the issue's AOT
    // acceptance), and the program self-checks the lens laws and the shared /
    // subtype-only / nested pointers.
    final compiled = Process.runSync('dart', [
      'compile',
      'exe',
      'bin/main.dart',
      '-o',
      'main',
    ], workingDirectory: probe.path);
    expect(
      compiled.exitCode,
      0,
      reason:
          'dart compile exe failed:\n'
          '${compiled.stdout}\n${compiled.stderr}',
    );

    final run = Process.runSync(
      '${probe.path}/main',
      const [],
      workingDirectory: probe.path,
    );
    expect(
      run.exitCode,
      0,
      reason:
          'generated resolver failed at runtime:\n'
          '${run.stdout}\n${run.stderr}',
    );
    expect(run.stdout.toString(), contains('ALL CHECKS PASSED'));
  });
}

/// Every `resolvePath(...) { … }` body in the generated surface, concatenated.
///
/// The resolver is extracted so the structural assertions scan it alone, never
/// the whole part (issue #1132 review): brace matching skips string literals,
/// so a `}` inside an emitted message cannot end a body early.
String _resolvePathBodies(String source) {
  final bodies = StringBuffer();
  var index = source.indexOf('resolvePath(');
  while (index != -1) {
    final open = source.indexOf('{', index);
    if (open == -1) break;
    var depth = 0;
    var quote = '';
    var escaped = false;
    var end = open;
    for (; end < source.length; end++) {
      final char = source[end];
      if (quote.isNotEmpty) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == quote) {
          quote = '';
        }
        continue;
      }
      if (char == "'" || char == '"') {
        quote = char;
        continue;
      }
      if (char == '{') depth++;
      if (char == '}') {
        depth--;
        if (depth == 0) {
          end++;
          break;
        }
      }
    }
    bodies.writeln(source.substring(index, end));
    index = source.indexOf('resolvePath(', end);
  }
  return bodies.toString();
}

/// The executed program: lens laws and the three pointer disciplines, all
/// against the REAL generated surface.
const _mainSource = r'''
import 'dart:io';

import 'package:issue_230_probe/generated.dart';

void _check(bool condition, String label) {
  if (!condition) throw StateError('FAILED: $label');
}

void main() {
  // ── Lens laws on an entity, a state and a value (the issue's repro) ──────
  final product = Product.fromTrusted(id: 'p1', name: 'Widget');
  _check(Product.lenses.id.get(product) == 'p1', 'entity lens get');
  _check(Product.lenses.id.set(product, 'p2').id == 'p2', 'entity lens set');
  // put-get: get(set(root, v)) == v
  _check(Product.lenses.name.get(Product.lenses.name.set(product, 'Gadget')) ==
      'Gadget', 'entity put-get');
  // get-put: set(root, get(root)) == root
  _check(Product.lenses.name.set(product, Product.lenses.name.get(product)) ==
      product, 'entity get-put');

  final state = ReadyState.fromTrusted(label: 'L', detail: 'D');
  _check(ReadyState.lenses.detail.get(state) == 'D', 'state lens get');
  _check(ReadyState.lenses.detail.set(state, 'D2').detail == 'D2',
      'state lens set');
  _check(ReadyState.lenses.detail.set(state, ReadyState.lenses.detail.get(state)) ==
      state, 'state get-put');

  final greeting = Greeting.fromTrusted(message: 'hi');
  _check(Greeting.lenses.message.get(greeting) == 'hi', 'value lens get');
  _check(
      Greeting.lenses.message.set(greeting, Greeting.lenses.message.get(greeting)) ==
          greeting,
      'value get-put');

  // ── resolvePath: the issue's exact pointers ──────────────────────────────
  _check(Product.resolvePath('/name')!.get(product) == 'Widget', 'Product /name');
  _check(UiState.resolvePath('/detail')!.get(state) == 'D', 'UiState /detail');

  // ── Shared + subtype-only pointers across a three-level hierarchy ────────
  final button = ZfaButtonNode.fromTrusted(
      contractId: 'c1', mode: 'edit', label: 'OK');
  final text = ZfaTextNode.fromTrusted(contractId: 'c2', text: 'hello');

  // Shared pointer resolves for ANY subtype.
  _check(UiNode.resolvePath('/contractId')!.get(button) == 'c1',
      'shared /contractId on button');
  _check(UiNode.resolvePath('/contractId')!.get(text) == 'c2',
      'shared /contractId on text');

  // Subtype-only pointer resolves where applicable ...
  _check(UiNode.resolvePath('/mode')!.get(button) == 'edit',
      'subtype-only /mode on button');
  _check(UiNode.resolvePath('/label')!.get(button) == 'OK',
      'subtype-only /label on button');
  // ... and answers null (never throws) on an inapplicable subtype.
  _check(UiNode.resolvePath('/mode')!.get(text) == null,
      'subtype-only /mode null on text');
  _check(UiNode.resolvePath('/label')!.get(text) == null,
      'subtype-only /label null on text');
  _check(UiNode.resolvePath('/text')!.get(button) == null,
      'subtype-only /text null on button');
  _check(UiNode.resolvePath('/text')!.get(text) == 'hello',
      'subtype-only /text on text');

  // Unknown pointer answers null.
  _check(UiNode.resolvePath('/nope') == null, 'unknown pointer null');

  // ── Nested pointer delegation: /editDraft/price ──────────────────────────
  final draft = EditDraft.fromTrusted(title: 'T', price: 9.5);
  final ui = ProductUiState.fromTrusted(editDraft: draft, selectedTab: 2);
  _check(ProductUiState.resolvePath('/editDraft/price')!.get(ui) == 9.5,
      'nested /editDraft/price get');
  final bumped =
      ProductUiState.resolvePath('/editDraft/price')!.set(ui, 19.99);
  _check(bumped.editDraft.price == 19.99 && bumped.selectedTab == 2,
      'nested /editDraft/price set keeps siblings');
  _check(ProductUiState.resolvePath('/editDraft/nope') == null,
      'nested unknown leaf null');

  // The #193 O(depth) acceptance is asserted structurally in the Dart test
  // (issue #1117): a wall-clock ratio measures host load, and the shape it
  // protected — a switch over the pointer, no regex or mirrors — is
  // deterministic to assert.
  stdout.writeln('ALL CHECKS PASSED');
}
''';
