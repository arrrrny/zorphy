// arrrrny/zorphy#1238: a union-typed field loses either the GraphQL
// `__typename` codec or its sealed type, mock seed and assignability.
//
// The fixture (test/support/union_interface_fixture.dart) builds a union root
// that implements `<Union>GraphqlWire` and an entity carrying it as both the
// sealed root and the interface, with the REAL shared-part builder output.
// Before the fix this program printed:
//
//   decode: FAIL: Bad state: Boundary decode failed for target type Doc with
//     1 violation: /price/kind expected String
//     (one of: price_range, price_single) but got null;
//   mock: FAIL: Unsupported operation: DocMockData has no seedable value:
//     wirePrice is PriceGraphqlWire, which this emitter cannot seed
//
// and now passes every path, including the patch envelope.

@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';

import '../support/union_interface_fixture.dart';

void main() {
  test(
    'a union field decodes its GraphQL wire, seeds and stays assignable',
    () async {
      final dir = await buildUnionInterfaceFixture();
      final output = runUnionInterfaceProgram(dir);
      expect(output, contains('decode: OK'), reason: 'output:\n$output');
      expect(output, contains('rogue: OK'), reason: 'output:\n$output');
      expect(output, contains('patch: OK'), reason: 'output:\n$output');
      expect(
        output,
        contains('patch collections: OK'),
        reason: 'output:\n$output',
      );
      expect(output, contains('patch rogue: OK'), reason: 'output:\n$output');
      expect(output, contains('mock: OK'), reason: 'output:\n$output');
      expect(
        output,
        contains('ALL UNION INTERFACE CHECKS PASSED'),
        reason: 'output:\n$output',
      );
    },
  );
}
