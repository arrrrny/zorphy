import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

// Feature 824 (specs/824-mutation-ratchet-survivors): pins the surviving mutant of
// lib/src/contract_test/zorphy_contract_spec.dart.
//
// L54 `pointerPath = pointerPath ?? '/${wireKey ?? name}'` -> `'*...'`:
// a JSON pointer is rooted at `/` (RFC 6901); a `*` root names no path a JSON
// document has, so every `resolvePath` lookup on a field without an explicit
// pointer would miss.

void main() {
  group('ZorphyContractFieldSpec.pointerPath default (L54)', () {
    test('defaults to the slash-prefixed field name', () {
      const spec = ZorphyContractFieldSpec(
        name: 'sequence',
        dartTypeSource: 'int',
        typeKind: ContractFieldTypeKind.int,
      );
      expect(spec.wireKey, 'sequence');
      expect(spec.pointerPath, '/sequence');
    });

    test('defaults to the slash-prefixed wire key when one is given', () {
      const spec = ZorphyContractFieldSpec(
        name: 'sequence',
        dartTypeSource: 'int',
        typeKind: ContractFieldTypeKind.int,
        wireKey: 'seq_no',
      );
      expect(spec.wireKey, 'seq_no');
      expect(spec.pointerPath, '/seq_no');
    });

    test('an explicit pointer path is kept verbatim', () {
      const spec = ZorphyContractFieldSpec(
        name: 'sequence',
        dartTypeSource: 'int',
        typeKind: ContractFieldTypeKind.int,
        pointerPath: '/nested/sequence',
      );
      expect(spec.pointerPath, '/nested/sequence');
    });
  });
}
