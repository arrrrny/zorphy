// Spawn-free evaluated proof for the polymorphic patch emitter (issue #415).
//
// The mutation scope is `test/runtime/` (zero process spawns). The emitter
// branches that the proof layer (`test/golden/`) covers with a byte-for-byte
// golden were, until now, only exercised here through `contains()` pre-checks
// (`patch_wire_generation_guard_test.dart`), which a source-text mutation can
// slip past. This file adds the EVALUATED counterweight the issue asks for: it
// RUNS `PolymorphicPatchEmitter` (a pure, spawn-free function) and asserts the
// emitted source equals the committed golden fixture region (whitespace-
// normalized, string-literal-preserving — the same `_normalize` the golden
// uses). A mutation that changes the emitted surface fails the equality, so the
// runtime scope now kills the emitter mutants the proof layer owns.
//
// The fixtures under `test/runtime/fixtures/` ARE the emitter output (the golden
// regions), so this comparison is exact by construction and stays green until
// the emission changes on purpose (regenerate the fixture then, as the golden
// reason string says).

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

const _fixturePath = 'test/runtime/fixtures/notification.dart';
const _intermediateFixturePath = 'test/runtime/fixtures/intermediate.dart';

/// The fixture region between [start] and [end] markers, trimmed.
String _fixtureRegion(String path, String start, String end) {
  final source = File(path).readAsStringSync();
  final from = source.indexOf(start);
  final to = source.indexOf(end);
  expect(from, isNot(-1), reason: 'fixture must carry $start');
  expect(to, isNot(-1), reason: 'fixture must carry $end');
  return source.substring(from + start.length, to).trim();
}

/// Collapses formatting whitespace but preserves whitespace inside a string
/// literal's content — identical to the golden harness (`polymorphic_patch_
/// golden_test.dart`), so a locally resolved `dart_style` patch release that
/// re-wraps a long literal does not drift the comparison while a changed
/// literal token still fails (zorphy#260).
String _normalize(String source) {
  final buffer = StringBuffer();
  final frames = <_NormalizeFrame>[_NormalizeFrame.code()];
  var pendingSpace = false;

  void flushSpace() {
    if (pendingSpace && buffer.isNotEmpty) buffer.write(' ');
    pendingSpace = false;
  }

  for (var i = 0; i < source.length; i++) {
    final frame = frames.last;
    final c = source[i];

    if (frame.isString) {
      buffer.write(c);
      if (frame.escaped) {
        frame.escaped = false;
      } else if (c == r'\' && !frame.raw) {
        frame.escaped = true;
      } else if (frame.triple &&
          c == frame.quote &&
          i + 2 < source.length &&
          source[i + 1] == frame.quote &&
          source[i + 2] == frame.quote) {
        buffer.write(source[i + 1]);
        buffer.write(source[i + 2]);
        i += 2;
        frames.removeLast();
      } else if (!frame.triple && c == frame.quote) {
        frames.removeLast();
      } else if (c == r'$' && i + 1 < source.length && source[i + 1] == '{') {
        buffer.write('{');
        i++;
        frames.add(_NormalizeFrame.interpolation());
      }
      continue;
    }

    if (c == ' ' || c == '\n' || c == '\r' || c == '\t') {
      pendingSpace = true;
      continue;
    }

    final isQuote = c == r"'" || c == r'"';
    if (isQuote) {
      flushSpace();
      final raw = i > 0 && source[i - 1] == 'r';
      final triple =
          i + 2 < source.length && source[i + 1] == c && source[i + 2] == c;
      buffer.write(c);
      if (triple) {
        buffer.write(c);
        buffer.write(c);
        i += 2;
      }
      frames.add(_NormalizeFrame.string(c, triple, raw));
      continue;
    }

    flushSpace();
    buffer.write(c);
    if (c == '{' && frame.braceDepth > 0) {
      frame.braceDepth++;
    } else if (c == '}' && frame.braceDepth > 0) {
      frame.braceDepth--;
      if (frame.braceDepth == 0) frames.removeLast();
    }
  }
  return buffer.toString();
}

class _NormalizeFrame {
  _NormalizeFrame.code()
    : quote = '',
      triple = false,
      raw = false,
      escaped = false,
      braceDepth = 0;

  _NormalizeFrame.interpolation()
    : quote = '',
      triple = false,
      raw = false,
      escaped = false,
      braceDepth = 1;

  _NormalizeFrame.string(this.quote, this.triple, this.raw)
    : escaped = false,
      braceDepth = 0;

  final String quote;
  final bool triple;
  final bool raw;
  bool escaped;
  int braceDepth;

  bool get isString => quote.isNotEmpty;
}

List<NameTypeClassComment> _rootFields() => [
  NameTypeClassComment('id', 'String', ''),
  NameTypeClassComment('readAt', 'DateTime?', ''),
];

List<NameTypeClassComment> _orderFields() => [
  NameTypeClassComment('id', 'String', ''),
  NameTypeClassComment('readAt', 'DateTime?', ''),
  NameTypeClassComment('itemCount', 'int', ''),
];

List<NameTypeClassComment> _priceDropFields() => [
  NameTypeClassComment('id', 'String', ''),
  NameTypeClassComment('readAt', 'DateTime?', ''),
  NameTypeClassComment('newPrice', 'double', ''),
];

void main() {
  group('emitter evaluated byte-exact proof (issue #415)', () {
    test('emitRoot matches the GOLDEN-POLY-ROOT fixture (evaluated)', () {
      final emitted = PolymorphicPatchEmitter().emitRoot(
        rootName: 'Notification',
        fields: _rootFields(),
        subtypeNames: const ['OrderNotification', 'PriceDropNotification'],
      );
      expect(
        _normalize(emitted),
        _normalize(
          _fixtureRegion(
            _fixturePath,
            '// GOLDEN-POLY-ROOT-START',
            '// GOLDEN-POLY-ROOT-END',
          ),
        ),
        reason:
            'regenerate $_fixturePath if the root emission changed on purpose',
      );
    });

    test('emitSubtypePatch(Order) matches the GOLDEN-POLY-ORDER fixture', () {
      final emitted = PolymorphicPatchEmitter().emitSubtypePatch(
        subtypeName: 'OrderNotification',
        rootName: 'Notification',
        fields: _orderFields(),
        sharedFields: const ['id', 'readAt'],
      );
      expect(
        _normalize(emitted),
        _normalize(
          _fixtureRegion(
            _fixturePath,
            '// GOLDEN-POLY-ORDER-START',
            '// GOLDEN-POLY-ORDER-END',
          ),
        ),
        reason:
            'regenerate $_fixturePath if the order emission changed on purpose',
      );
    });

    test('emitSubtypePatch(PriceDrop) matches the GOLDEN-POLY-PRICE fixture', () {
      final emitted = PolymorphicPatchEmitter().emitSubtypePatch(
        subtypeName: 'PriceDropNotification',
        rootName: 'Notification',
        fields: _priceDropFields(),
        sharedFields: const ['id', 'readAt'],
      );
      expect(
        _normalize(emitted),
        _normalize(
          _fixtureRegion(
            _fixturePath,
            '// GOLDEN-POLY-PRICE-START',
            '// GOLDEN-POLY-PRICE-END',
          ),
        ),
        reason:
            'regenerate $_fixturePath if the price-drop emission changed on purpose',
      );
    });

    test(
      'emitIntermediatePatch matches the GOLDEN-POLY-INTERMEDIATE fixture',
      () {
        final emitted = const PolymorphicPatchEmitter().emitIntermediatePatch(
          name: 'SystemEvent',
          rootName: 'Event',
          basePatchName: 'EventPatch',
          fields: [
            NameTypeClassComment('id', 'String', ''),
            NameTypeClassComment('source', 'String', ''),
            NameTypeClassComment('payload', 'Object', ''),
          ],
          sharedFields: const ['id'],
          leafNames: const ['DeployEvent', 'AlertEvent'],
          leafFieldTypes: const {
            'DeployEvent': {
              'id': 'String',
              'source': 'String',
              'payload': 'String',
            },
            'AlertEvent': {
              'id': 'String',
              'source': 'String',
              'payload': 'int',
            },
          },
        );
        expect(
          _normalize(emitted),
          _normalize(
            _fixtureRegion(
              _intermediateFixturePath,
              '// GOLDEN-POLY-INTERMEDIATE-START',
              '// GOLDEN-POLY-INTERMEDIATE-END',
            ),
          ),
          reason:
              'regenerate $_intermediateFixturePath if the intermediate emission '
              'changed on purpose',
        );
      },
    );
  });
}
