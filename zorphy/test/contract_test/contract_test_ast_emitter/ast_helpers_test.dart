// Paired test for
// `lib/src/contract_test/contract_test_ast_emitter/ast_helpers.dart`.
//
// `_string` is the ONLY place a wire key, pointer or description becomes a
// Dart literal. A backslash it fails to escape either changes the value
// (`\t` becomes a tab) or leaves the literal unterminated and the generated
// test file unparsable. `_lensVar` is the other helper: a pointer is not an
// identifier, so the local it names must be sanitized and Pascal-cased.

import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

ZorphyContractSpec _spec({String wireKey = 'tricky', String? pointerPath}) =>
    ZorphyContractSpec(
      sourceLibraryUri: 'package:sample/record.dart',
      archetypeName: 'Record',
      kind: ZorphyArchetypeKind.value,
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'Record',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'tricky',
              wireKey: wireKey,
              pointerPath: pointerPath ?? '/$wireKey',
              dartTypeSource: 'String',
              typeKind: ContractFieldTypeKind.string,
            ),
          ],
          pointerPaths: <String>[pointerPath ?? '/$wireKey'],
        ),
      ],
    );

void main() {
  test('escapes backslash, quote and dollar in one literal', () {
    final emitted = ContractTestAstEmitter().emit(_spec(wireKey: r"a'b\c$d"));

    expect(
      emitted,
      contains(r"expect(RecordFields.tricky.jsonKey, equals('a\'b\\c\$d'));"),
    );
    expect(
      emitted,
      contains(r"expect(RecordFields.tricky.pointer, equals('/a\'b\\c\$d'));"),
    );
  });

  test('a trailing backslash cannot unterminate the literal', () {
    // The old `replaceAll(r'\\', r'\\\\')` only escaped an existing PAIR, so a
    // single trailing backslash emitted `'abc\'` — an unterminated literal.
    final emitted = ContractTestAstEmitter().emit(
      _spec(wireKey: r'abc\', pointerPath: '/abc'),
    );

    expect(emitted, contains(r"'abc\\'"));
    expect(emitted, isNot(contains(r"'abc\'")));
  });

  test('a pointer names a lowerCamelCase lens local', () {
    final emitted = ContractTestAstEmitter().emit(
      _spec(wireKey: 'line-item', pointerPath: '/line-items/2'),
    );

    expect(emitted, contains('final lensLineItems2 ='));
    expect(emitted, contains("resolvePath('/line-items/2')"));
    expect(emitted, isNot(contains('lens_line')));
  });

  test('an inner uppercase segment stays in the lens local', () {
    // The splitter char class is `[^A-Za-z0-9+]`. A mutant that breaks the
    // A-Z range (`A-Z` -> `A+Z`) turns an inner uppercase letter into a
    // separator and renames the emitted local; the lower-case pointer above
    // never reaches the A-Z range, so the exact local is pinned here (#1373).
    final emitted = ContractTestAstEmitter().emit(
      _spec(wireKey: 'lineItemCount', pointerPath: '/lineItemCount/0'),
    );

    expect(emitted, contains('final lensLineItemCount0 ='));
    expect(emitted, contains("resolvePath('/lineItemCount/0')"));
  });
}
