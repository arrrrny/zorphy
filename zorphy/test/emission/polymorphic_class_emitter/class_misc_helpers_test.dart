// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_misc_helpers.dart:
// the library-private `copyWith` sentinel declarations.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';

void main() {
  test('the sentinel declarations are the type, its const and a safe identity '
      'check', () {
    final code = ZorphyEmitter().emitSpecs(
      const PolymorphicClassEmitter().sentinelDeclarations(),
    );

    // A DEDICATED private type: a caller's `const Object()` must never be
    // identical to the sentinel, or an explicit value reads as omission.
    expect(code, contains('final class _ZorphyCopyWithSentinel'));
    expect(
      code,
      contains('const Object _sentinel = _ZorphyCopyWithSentinel();'),
    );
    // The identity test is top-level, so a carrier parameter named
    // `identical` cannot shadow it (review finding on #435).
    expect(
      code,
      contains('bool _zorphyCopyWithIdentical(Object? a, Object? b)'),
    );
    expect(code, contains('return identical(a, b);'));
  });
}
