// Paired test for lib/src/archetype_bases.dart: the shared wire contract every
// archetype family inherits.
//
// The recursion policy is the part of that contract a consumer can trip over,
// so it is pinned here rather than left to whichever literal the declaration
// happens to carry: `zorphyWireMaxDepth` is the one number the no-argument
// `toWire()` bounds itself with, and an encode past it fails instead of
// recursing without a bound.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// The shape a generated archetype has: a `toWire()` that takes the optional
/// recursion parameters and guards on them.
///
/// The defaults name [zorphyWireMaxDepth], exactly as the base declaration
/// does, so the no-argument call is bounded by the same number.
final class _Bounded implements ZorphyPolymorphicBase {
  const _Bounded(this.reached);

  /// The depth this value reports it was encoded at.
  final int reached;

  @override
  Map<String, Object?> toWire({
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
  }) {
    final effectiveDepth = depth + reached;
    if (effectiveDepth > maxDepth) {
      throw StateError(
        'max_depth_exceeded: depth $effectiveDepth > maxDepth $maxDepth',
      );
    }
    return <String, Object?>{'depth': effectiveDepth};
  }
}

/// A value that does not bound its recursion — the base contract says an
/// implementation may ignore the parameters, so it accepts and drops them.
final class _Unbounded implements ZorphyValueBase {
  const _Unbounded();

  @override
  Map<String, Object?> toWire({
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
  }) => const <String, Object?>{'kind': 'value'};
}

void main() {
  group('zorphyWireMaxDepth', () {
    test('is the published recursion bound', () {
      expect(
        zorphyWireMaxDepth,
        64,
        reason:
            'the bound is public contract: a consumer encoding a base-typed '
            'value relies on 64 levels before the encode fails',
      );
    });

    test('bounds the no-argument toWire()', () {
      expect(const _Bounded(0).toWire(), <String, Object?>{'depth': 0});

      // Exactly at the bound succeeds; one level past it does not, so the
      // constant is the number the guard actually sees.
      expect(const _Bounded(zorphyWireMaxDepth).toWire(), <String, Object?>{
        'depth': 64,
      });
      expect(
        () => const _Bounded(zorphyWireMaxDepth + 1).toWire(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'max_depth_exceeded: depth 65 > maxDepth 64',
          ),
        ),
      );
    });

    test('a caller can narrow it', () {
      expect(
        () => const _Bounded(0).toWire(maxDepth: 0),
        returnsNormally,
        reason: 'depth 0 is inside a zero bound',
      );
      expect(
        () => const _Bounded(1).toWire(maxDepth: 0),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('ZorphyPolymorphicBase', () {
    test('is implemented by every archetype family marker', () {
      expect(const _Unbounded(), isA<ZorphyPolymorphicBase>());
      expect(const _Unbounded(), isA<ZorphyValueBase>());
      expect(const _Unbounded().toWire(), <String, Object?>{'kind': 'value'});
    });

    test('a no-argument toWire() is callable through the base type', () {
      const ZorphyWireEncodable encodable = _Bounded(3);
      expect(encodable.toWire(), <String, Object?>{'depth': 3});
    });
  });
}
