import 'package:test/test.dart';
import 'package:zorphy_annotation/src/boundary.dart';

/// Pairs with `lib/src/boundary.dart` (AGENTS.md §3.9, issue #1118).
///
/// The boundary result is the trust-boundary contract: a decode either yields
/// a value or a diagnosable error, never a raw `TypeError`.
void main() {
  group('BoundaryOk', () {
    test('isOk, valueOrNull and fold see the value', () {
      const ok = BoundaryOk<int>(7);
      expect(ok.isOk, isTrue);
      expect(ok.valueOrNull, 7);
      expect(ok.fold((value) => value * 2, (_) => -1), 14);
      expect(ok.getOrThrow(), 7);
    });

    test('equality is value equality and hash-stable', () {
      expect(const BoundaryOk<int>(1), const BoundaryOk<int>(1));
      expect(
        const BoundaryOk<int>(1).hashCode,
        const BoundaryOk<int>(1).hashCode,
      );
      expect(const BoundaryOk<int>(1), isNot(const BoundaryOk<int>(2)));
    });

    test('equality is symmetric across type arguments', () {
      const numOk = BoundaryOk<num>(1);
      const intOk = BoundaryOk<int>(1);
      expect(intOk == numOk, numOk == intOk);
      expect(intOk == numOk, isFalse);
    });

    test('hashCode distinguishes the type argument', () {
      const numOk = BoundaryOk<num>(1);
      const intOk = BoundaryOk<int>(1);
      // == distinguishes the type arguments (covariant generics make
      // `is BoundaryOk<T>` directional) ...
      expect(intOk, isNot(numOk));
      // ... and hashCode must not collide across it (#1573).
      expect(intOk.hashCode, isNot(numOk.hashCode));
    });
  });

  group('BoundaryErr', () {
    const violation = FieldViolation(
      path: '/items[2]/price',
      expected: 'double',
      actual: 'String ("free")',
    );

    test('isOk and valueOrNull are the failure shape', () {
      const err = BoundaryErr<int>(targetType: 'User', violations: [violation]);
      expect(err.isOk, isFalse);
      expect(err.valueOrNull, isNull);
      expect(err.fold((value) => value, (error) => -1), -1);
    });

    test('equality compares target type and violations', () {
      expect(
        const BoundaryErr<int>(targetType: 'User', violations: [violation]),
        const BoundaryErr<int>(targetType: 'User', violations: [violation]),
      );
      expect(
        const BoundaryErr<int>(targetType: 'User', violations: [violation]),
        isNot(const BoundaryErr<int>(targetType: 'Post', violations: [])),
      );
    });

    test('equality is symmetric across type arguments', () {
      const numErr = BoundaryErr<num>(targetType: 'X', violations: []);
      const intErr = BoundaryErr<int>(targetType: 'X', violations: []);
      expect(intErr == numErr, numErr == intErr);
      expect(intErr == numErr, isFalse);
    });

    test('getOrThrow names the target type and every violation', () {
      const err = BoundaryErr<int>(
        targetType: 'User',
        violations: [
          violation,
          FieldViolation(path: '/name', expected: 'String', actual: 'int'),
        ],
      );
      expect(
        () => err.getOrThrow(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('User'),
              contains('2 violations'),
              contains('/items[2]/price'),
              contains('expected double'),
              contains('but got String ("free")'),
              contains('/name'),
            ),
          ),
        ),
      );
    });

    test('getOrThrow reports a singular violation and an empty list', () {
      expect(
        () => const BoundaryErr<int>(
          targetType: 'User',
          violations: [violation],
        ).getOrThrow(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('1 violation:'),
          ),
        ),
      );
      expect(
        () => const BoundaryErr<int>(
          targetType: 'User',
          violations: [],
        ).getOrThrow(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('with no field violations'),
          ),
        ),
      );
    });
  });

  group('FieldViolation', () {
    test('equality covers every field, code included', () {
      const base = FieldViolation(
        path: '/a',
        expected: 'int',
        actual: 'String',
      );
      expect(
        base,
        const FieldViolation(path: '/a', expected: 'int', actual: 'String'),
      );
      expect(
        base,
        isNot(
          const FieldViolation(path: '/b', expected: 'int', actual: 'String'),
        ),
      );
      expect(
        const FieldViolation(
          path: '/a',
          expected: 'int',
          actual: 'String',
          code: 'unknown_field',
        ),
        isNot(base),
      );
    });
  });

  group('AC6 ZorphyBoundaryResult ergonomics (#1445)', () {
    test('toString describes the error with the target type', () {
      final err = BoundaryErr<String>(
        targetType: 'String',
        violations: [
          const FieldViolation(path: '/a', expected: 'int', actual: 'String'),
        ],
      );
      expect(err.toString(), contains('Boundary decode failed'));
      expect(err.toString(), contains('String'));
    });

    test('getOrThrow message includes a violation code', () {
      final err = BoundaryErr<String>(
        targetType: 'String',
        violations: [
          const FieldViolation(
            path: '/a',
            expected: 'int',
            actual: 'String',
            code: 'unknown_field',
          ),
        ],
      );
      expect(
        () => err.getOrThrow(),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('unknown_field'),
          ),
        ),
      );
    });

    test('violations is unmodifiable', () {
      final err = BoundaryErr<String>(
        targetType: 'String',
        violations: [
          const FieldViolation(path: '/a', expected: 'int', actual: 'String'),
        ],
      );
      expect(
        () => err.violations.add(
          const FieldViolation(path: '/b', expected: 'int', actual: 'String'),
        ),
        throwsUnsupportedError,
      );
    });

    test('hashCode distinguishes the type argument', () {
      final violations = <FieldViolation>[
        const FieldViolation(path: '/a', expected: 'int', actual: 'String'),
      ];
      final intErr = BoundaryErr<int>(targetType: 'T', violations: violations);
      final stringErr = BoundaryErr<String>(
        targetType: 'T',
        violations: violations,
      );
      // == distinguishes the type ...
      expect(intErr, isNot(stringErr));
      // ... and hashCode must not collide across it (#1445).
      expect(intErr.hashCode, isNot(stringErr.hashCode));
    });
  });
}
