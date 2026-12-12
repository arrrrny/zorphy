// Exercises the v2 `Opt` surface on purpose until 3.9.0 removes it.
// ignore_for_file: deprecated_member_use
import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('Opt construction and state', () {
    test('empty has no value and reports empty', () {
      final value = Opt.empty<String>();
      expect(value.value, isNull);
      expect(value.isPresent, isFalse);
      expect(value.isEmpty, isTrue);
    });

    test('of preserves a non-null value and reports present', () {
      final value = Opt.of<String>('value');
      expect(value.value, 'value');
      expect(value.isPresent, isTrue);
      expect(value.isEmpty, isFalse);
    });

    test('ofNullable preserves both null and non-null values', () {
      final empty = Opt.ofNullable<String>(null);
      final present = Opt.ofNullable<String>('value');
      expect(empty.value, isNull);
      expect(empty.isEmpty, isTrue);
      expect(present.value, 'value');
      expect(present.isPresent, isTrue);
    });

    test('extension wraps nullable and non-null receivers', () {
      final String? empty = null;
      final present = 'value'.opt();
      expect(empty.opt().isEmpty, isTrue);
      expect(present.value, 'value');
      expect(present.isPresent, isTrue);
    });
  });

  group('Opt fallback behavior', () {
    test('orElse returns the wrapped value without using the fallback', () {
      expect(Opt.of<int>(7).orElse(9), 7);
    });

    test('orElse returns the fallback when empty', () {
      expect(Opt.empty<int>().orElse(9), 9);
    });

    test('orElseGet calls the supplier only when empty', () {
      var calls = 0;
      int supply() {
        calls++;
        return 9;
      }

      expect(Opt.of<int>(7).orElseGet(supply), 7);
      expect(calls, 0);
      expect(Opt.empty<int>().orElseGet(supply), 9);
      expect(calls, 1);
    });
  });

  group('Opt side effects and mapping', () {
    test('ifPresent calls the consumer once with a present value', () {
      final seen = <int>[];
      Opt.of<int>(7).ifPresent(seen.add);
      expect(seen, [7]);
    });

    test('ifPresent does not call the consumer when empty', () {
      var calls = 0;
      Opt.empty<int>().ifPresent((_) => calls++);
      expect(calls, 0);
    });

    test('map transforms a present value', () {
      final mapped = Opt.of<int>(7).map((value) => 'value=$value');
      expect(mapped.value, 'value=7');
      expect(mapped.isPresent, isTrue);
    });

    test('map does not call the mapper when empty', () {
      var calls = 0;
      final mapped = Opt.empty<int>().map<String>((_) {
        calls++;
        return 'unexpected';
      });
      expect(calls, 0);
      expect(mapped.isEmpty, isTrue);
      expect(mapped.value, isNull);
    });

    test('map preserves a null mapper result as empty', () {
      final mapped = Opt.of<int>(7).map<String?>((_) => null);
      expect(mapped.isEmpty, isTrue);
      expect(mapped.value, isNull);
    });
  });
}
