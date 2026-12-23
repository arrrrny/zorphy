// Paired test for zorphy/lib/src/parser/polymorphic_ir/diagnostic.dart: the
// stable wire code of every diagnostic. The two intent-digest codes added by
// zorphy#1273 are pinned here because they are part of the generator's public
// error surface (an author's build log names them).

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyDiagnostic _diagnostic(ZorphyDiagnosticCode code) =>
    ZorphyDiagnostic(code: code, nodeName: r'$Probe', message: 'probe message');

void main() {
  group('ZorphyDiagnostic wire codes (zorphy#1273)', () {
    test('an invalid identity renders as ZORPHY_E009', () {
      final diagnostic = _diagnostic(
        ZorphyDiagnosticCode.e009InvalidIntentIdentity,
      );

      expect(diagnostic.codeName, 'ZORPHY_E009');
      expect(diagnostic.render(), r'ZORPHY_E009: $Probe — probe message');
    });

    test('a redacted digest field renders as ZORPHY_E010', () {
      final diagnostic = _diagnostic(ZorphyDiagnosticCode.e010RedactedInDigest);

      expect(diagnostic.codeName, 'ZORPHY_E010');
      expect(diagnostic.render(), r'ZORPHY_E010: $Probe — probe message');
    });

    test('the location suffix is appended only when both are known', () {
      const located = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e009InvalidIntentIdentity,
        nodeName: r'$Probe',
        message: 'm',
        line: 3,
        column: 7,
      );
      const partial = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e009InvalidIntentIdentity,
        nodeName: r'$Probe',
        message: 'm',
        line: 3,
      );

      expect(located.render(), endsWith(' (3:7)'));
      expect(partial.render(), isNot(contains('(')));
    });

    test('both digest codes are errors', () {
      for (final code in [
        ZorphyDiagnosticCode.e009InvalidIntentIdentity,
        ZorphyDiagnosticCode.e010RedactedInDigest,
      ]) {
        expect(_diagnostic(code).isError, isTrue);
      }
    });
  });
}
