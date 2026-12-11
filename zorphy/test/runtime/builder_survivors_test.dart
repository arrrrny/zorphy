import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

// Row 985 (specs/985-mutation-ratchet-survivors): pins every surviving mutant
// from the promoted batch sweep of lib/builder.dart.
//
// L21 `options.config.isNotEmpty` -> negated: a configured builder must be
// rejected, and an empty one must build.
// L22 `keys.join(', ')` -> `join(',')`: the rejection message names the keys
// with the documented separator.
// L5 export URI -> `src*contract_test/...` / `src/contract_test*zorphy...`:
// importing the barrel and naming the re-exported symbols resolves the export.

void main() {
  group('zorphyBuilder options (L21-22)', () {
    test('rejects any builder option and names them', () {
      expect(
        () => zorphyBuilder(
          BuilderOptions(const <String, dynamic>{'a': 1, 'b': 2}),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('a, b'),
          ),
        ),
      );
    });

    test('accepts empty options', () {
      expect(zorphyBuilder(BuilderOptions.empty), isNotNull);
    });
  });

  group('barrel exports (L5)', () {
    test('re-exports the contract-test builder', () {
      expect(ZorphyContractTestBuilder, isNotNull);
      expect(zorphyContractTestBuilder(BuilderOptions.empty), isNotNull);
    });
  });
}
