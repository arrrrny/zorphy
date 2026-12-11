// `build_test` runs a real in-memory build whose wall time tracks machine load,
// not the code under test: ~3 s on an idle box, but it overran the 30 s default
// while four mutation shards were running and failed the 3.3.7 release gate.
// The same annotation the other compilation-driven runtime suites carry.
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_test_builder.dart';

// Row 985 (specs/985-mutation-ratchet-survivors): pins every surviving mutant
// from the promoted batch sweep of
// lib/src/contract_test/zorphy_contract_test_builder.dart.
//
// L21 `unsupported.isNotEmpty` -> negated: an unsupported option is rejected,
// and a supported one is not.
// L39 `key is String && value is String && key.isNotEmpty && value.isNotEmpty`
// -> negated: only non-empty string pairs survive the filter.
// L72-73 the `lib/{{}}.dart` -> `test/contracts/{{}}` mapping (key, value, and
// the entry itself): pinned by equality on `buildExtensions`.
// L90-92 the generic-archetype `skipped` list: a generic `$` archetype is
// named, a generic class that is not an archetype is not, and a non-empty list
// still writes the placeholder file.

/// Minimal `package:zorphy_annotation` stub so `build_test` resolves the
/// annotation constant values in memory, without a real pub resolution.
const String _annotationStub = r'''
library zorphy_annotation;

final class ZorphyValue {
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyValue({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}
''';

/// `build_test` hands a bare [Matcher] the raw output bytes, so the capture
/// matcher decodes them before recording the emitted source.
final class _Capture extends Matcher {
  _Capture(this.record);

  final void Function(String) record;

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) {
    final text = utf8.decode(item! as List<int>);
    record(text);
    return text.isNotEmpty;
  }

  @override
  Description describe(Description description) =>
      description.add('emits a non-empty contract test');
}

Matcher _capture(void Function(String) record) => _Capture(record);

void main() {
  group('buildExtensions (L72-73)', () {
    test('maps a library to the contract test beside test/', () {
      expect(
        ZorphyContractTestBuilder().buildExtensions,
        equals(const <String, List<String>>{
          r'^lib/{{}}.dart': <String>[
            'test/contracts/{{}}_zorphy_contract_test.dart',
          ],
        }),
      );
    });
  });

  group('builder options (L21, L39)', () {
    test('rejects an unsupported option', () {
      expect(
        () => zorphyContractTestBuilder(
          BuilderOptions(const <String, dynamic>{'nope': true}),
        ),
        throwsArgumentError,
      );
    });

    test('accepts empty and supported options', () {
      expect(zorphyContractTestBuilder(BuilderOptions.empty), isNotNull);
      expect(
        zorphyContractTestBuilder(
          BuilderOptions(const <String, dynamic>{
            'type_overrides': <String, dynamic>{},
          }),
        ),
        isNotNull,
      );
    });

    test('keeps only non-empty string type overrides', () {
      expect(
        readTypeOverrides(<Object?, Object?>{
          1: 'x',
          'a': 2,
          '': 'b',
          'c': '',
          'd': 'e',
        }),
        equals(const <String, String>{'d': 'e'}),
      );
      expect(readTypeOverrides(null), isEmpty);
      expect(readTypeOverrides('not a map'), isEmpty);
      expect(
        readTypeOverrides(const <String, String>{'a': 'b'}),
        equals(const <String, String>{'a': 'b'}),
      );
    });
  });

  group('generic archetypes (L90-92)', () {
    test('names generic \$-archetypes only and writes the placeholder', () async {
      String? captured;
      await testBuilder(
        ZorphyContractTestBuilder(),
        <String, Object>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/generic/box.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'box.zorphy.dart';

@ZorphyValue()
abstract class \$Box<T> {
  T get value;
}

class Helper<T> {}
''',
          'sample_pkg|lib/src/generic/box.zorphy.dart': "part of 'box.dart';\n",
        },
        rootPackage: 'sample_pkg',
        outputs: <String, Object>{
          'sample_pkg|test/contracts/src/generic/box_zorphy_contract_test.dart':
              _capture((String actual) => captured = actual),
        },
      );

      final generated = captured!;
      // The `$` archetype is named without its sigil...
      expect(generated, contains('Box'));
      // ...and the generic class that is not an archetype is not listed by
      // its `substring(1)` name (the `&&` -> `||` mutant would add `elper`).
      expect(generated, isNot(contains('elper')));
    });
  });
}
