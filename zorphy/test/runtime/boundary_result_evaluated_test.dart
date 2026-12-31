import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('Boundary result behavior', () {
    test('success preserves both non-null and nullable values', () {
      const result = BoundaryOk<int>(42);
      expect(result.isOk, isTrue);
      expect(result.valueOrNull, 42);
      expect(result.getOrThrow(), 42);

      const nullable = BoundaryOk<String?>(null);
      expect(nullable.isOk, isTrue);
      expect(nullable.valueOrNull, isNull);
      expect(nullable.getOrThrow(), isNull);
    });

    test('failure has no value and invokes only the error fold callback', () {
      final error = BoundaryErr<String>(
        targetType: 'String',
        violations: const [
          FieldViolation(path: '/name', expected: 'String', actual: 'int'),
        ],
      );
      var okCalls = 0;
      var errCalls = 0;

      expect(error.isOk, isFalse);
      expect(error.valueOrNull, isNull);
      expect(
        error.fold<String>(
          (_) {
            okCalls++;
            return 'ok';
          },
          (value) {
            errCalls++;
            return value.targetType;
          },
        ),
        'String',
      );
      expect(okCalls, 0);
      expect(errCalls, 1);
    });

    test('success invokes only the ok fold callback', () {
      const result = BoundaryOk<int>(7);
      var okCalls = 0;
      var errCalls = 0;

      expect(
        result.fold<int>(
          (value) {
            okCalls++;
            return value * 2;
          },
          (_) {
            errCalls++;
            return -1;
          },
        ),
        14,
      );
      expect(okCalls, 1);
      expect(errCalls, 0);
    });
  });

  group('Boundary error descriptions', () {
    test('describes an empty violation list exactly', () {
      final error = BoundaryErr<String>(
        targetType: 'String',
        violations: const [],
      );

      expect(
        () => error.getOrThrow(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Boundary decode failed for target type String with no field violations.',
          ),
        ),
      );
    });

    test('uses the singular form and exact details for one violation', () {
      final error = BoundaryErr<String>(
        targetType: 'String',
        violations: const [
          FieldViolation(path: '/name', expected: 'String', actual: 'int'),
        ],
      );

      expect(
        () => error.getOrThrow(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Boundary decode failed for target type String with 1 violation: '
                '/name expected String but got int;',
          ),
        ),
      );
    });

    test('uses the plural form and preserves violation order', () {
      final error = BoundaryErr<String>(
        targetType: 'String',
        violations: const [
          FieldViolation(path: '/name', expected: 'String', actual: 'int'),
          FieldViolation(path: '/age', expected: 'int', actual: 'String'),
        ],
      );

      expect(
        () => error.getOrThrow(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Boundary decode failed for target type String with 2 violations: '
                '/name expected String but got int; '
                '/age expected int but got String;',
          ),
        ),
      );
    });
  });

  group('Boundary value equality', () {
    test('BoundaryOk compares every value and has a stable ordered hash', () {
      final first = BoundaryOk<int>(42);
      final second = BoundaryOk<int>(42);

      expect(first, equals(second));
      expect(second, equals(first));
      // #1573: hashCode is runtimeType-based (Object.hash(runtimeType, value)),
      // not the raw class token — the raw-token hash collided BoundaryOk<int>
      // with BoundaryOk<num>. Assert the contract and the no-collision property.
      expect(first.hashCode, Object.hash(first.runtimeType, 42));
      expect(
        BoundaryOk<int>(42).hashCode,
        isNot(equals(BoundaryOk<num>(42).hashCode)),
      );
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(equals(BoundaryOk<int>(43))));
      expect(first, isNot(equals(BoundaryOk<num>(42))));
      expect(first, isNot(equals(Object())));
    });
  });

  group('BoundaryErr equality', () {
    test('compares target type and ordered violations', () {
      final first = _error('/name');
      final second = _error('/name');

      expect(first, equals(second));
      expect(second, equals(first));
      expect(first.hashCode, second.hashCode);
      expect({first, second}, hasLength(1));
      expect(first, isNot(equals(_error('/other'))));
      expect(
        first,
        isNot(
          equals(
            BoundaryErr<String>(
              targetType: 'String',
              violations: const [
                FieldViolation(
                  path: '/name',
                  expected: 'int',
                  actual: 'String',
                ),
              ],
            ),
          ),
        ),
      );
      expect(
        first,
        isNot(
          equals(
            BoundaryErr<String>(
              targetType: 'Other',
              violations: const [
                FieldViolation(
                  path: '/name',
                  expected: 'String',
                  actual: 'int',
                ),
              ],
            ),
          ),
        ),
      );
      expect(
        first,
        isNot(
          equals(
            BoundaryErr<num>(
              targetType: 'String',
              violations: const [
                FieldViolation(
                  path: '/name',
                  expected: 'String',
                  actual: 'int',
                ),
              ],
            ),
          ),
        ),
      );
      expect(first, isNot(equals(Object())));
    });
  });

  group('FieldViolation equality', () {
    test('compares and hashes path, expected, actual, and code in order', () {
      const violation = FieldViolation(
        path: '/name',
        expected: 'String',
        actual: 'int',
      );
      const withCode = FieldViolation(
        path: '/name',
        expected: 'String',
        actual: 'int',
        code: 'unknown_field',
      );

      expect(violation.hashCode, Object.hash('/name', 'String', 'int', null));
      expect(
        withCode.hashCode,
        Object.hash('/name', 'String', 'int', 'unknown_field'),
      );
      expect(
        violation,
        isNot(
          equals(
            const FieldViolation(
              path: '/other',
              expected: 'String',
              actual: 'int',
            ),
          ),
        ),
      );
      expect(
        violation,
        isNot(
          equals(
            const FieldViolation(path: '/name', expected: 'int', actual: 'int'),
          ),
        ),
      );
      expect(
        violation,
        isNot(
          equals(
            const FieldViolation(
              path: '/name',
              expected: 'String',
              actual: 'String',
            ),
          ),
        ),
      );
      expect(violation, isNot(equals(withCode)));
      expect(violation, isNot(equals(Object())));
    });
  });
}

BoundaryErr<String> _error(String path) => BoundaryErr<String>(
  targetType: 'String',
  violations: [FieldViolation(path: path, expected: 'String', actual: 'int')],
);
