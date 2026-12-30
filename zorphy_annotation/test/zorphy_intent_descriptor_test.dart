// Pair for `lib/src/zorphy_intent_descriptor.dart` (AGENTS.md rule 9):
// the seam's contract is what the generator emits against, so it is asserted
// here as the interface alone — a hand-written `const` descriptor, the shape
// `_<Intent>Descriptor` must satisfy, and the `BoundaryErr` answer a payload
// naming an unknown discriminator gets.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// The minimum an intent node carries: `ZorphyIntentBase` declares its wire
/// form and its replay identity.
final class _FakeIntent
    implements
        ZorphyIntentBase,
        ZorphyBoundedWireEncodable,
        ZorphyIntentDigestible {
  const _FakeIntent(this.nonce);

  final String nonce;

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'kind': 'fake_intent',
    'nonce': nonce,
  };

  @override
  String intentDigest() => 'fake_intent:$nonce';
}

/// A descriptor shaped exactly like the generated `_<Intent>Descriptor`: a
/// `const` class whose members are the DECLARED values, not reflection.
final class _FakeDescriptor implements ZorphyIntentDescriptor<_FakeIntent> {
  const _FakeDescriptor();

  @override
  String get intentName => 'fake_intent';

  @override
  bool get replaySafe => true;

  @override
  String get discriminator => 'kind';

  @override
  ZorphyBoundaryResult<_FakeIntent> fromWire(Map<String, Object?> raw) =>
      fromWireWith(raw, const <Type, Object? Function(Object?)>{});

  @override
  ZorphyBoundaryResult<_FakeIntent> fromWireWith(
    Map<String, Object?> raw,
    Map<Type, Object? Function(Object?)> decoders,
  ) {
    if (raw['kind'] != intentName) {
      return const BoundaryErr<_FakeIntent>(
        targetType: '_FakeIntent',
        violations: [
          FieldViolation(
            path: '/kind',
            expected: 'fake_intent',
            actual: 'unknown',
          ),
        ],
      );
    }
    return BoundaryOk(_FakeIntent(raw['nonce'] as String? ?? ''));
  }
}

void main() {
  const ZorphyIntentDescriptor<_FakeIntent> descriptor = _FakeDescriptor();

  test('the descriptor is const-constructible, like the emitted one', () {
    // A `static const descriptor` needs a const instance — the reason the
    // generated class carries an unnamed const constructor.
    expect(identical(descriptor, const _FakeDescriptor()), isTrue);
  });

  test('the seam exposes the declaration, never a type object', () {
    expect(descriptor.intentName, 'fake_intent');
    expect(descriptor.replaySafe, isTrue);
    expect(descriptor.discriminator, 'kind');
  });

  test('fromWire decodes the declared payload', () {
    final result = descriptor.fromWire(const {
      'kind': 'fake_intent',
      'nonce': 'n1',
    });
    expect(result.isOk, isTrue);
    expect(result.valueOrNull?.nonce, 'n1');
  });

  test(
    'fromWireWith carries the decoders map and decodes the same payload',
    () {
      // The map is the generic seam's only handle on a type parameter
      // (zorphy#998): a descriptor that ignored it could not decode a generic
      // intent at all.
      final result = descriptor.fromWireWith(
        const {'kind': 'fake_intent', 'nonce': 'n2'},
        {String: (value) => value},
      );
      expect(result.isOk, isTrue);
      expect(result.valueOrNull?.nonce, 'n2');
      // fromWire is the same decode with no decoders bound.
      final viaFromWire = descriptor.fromWire(const {
        'kind': 'fake_intent',
        'nonce': 'n2',
      });
      expect(viaFromWire.isOk, isTrue);
      expect(viaFromWire.valueOrNull?.nonce, result.valueOrNull?.nonce);
    },
  );

  test('an unknown discriminator is a BoundaryErr, never a throw', () {
    final result = descriptor.fromWire(const {'kind': 'nope'});
    expect(result, isA<BoundaryErr<_FakeIntent>>());
    expect(result.valueOrNull, isNull);
  });

  test('the annotation carries the declared name next to replaySafe', () {
    const named = ZorphyIntent(replaySafe: false, name: 'refreshListings');
    expect(named.name, 'refreshListings');
    expect(named.replaySafe, isFalse);
    // Unset stays unset so the generator derives the name from the class.
    expect(const ZorphyIntent(replaySafe: true).name, isNull);
  });

  test(
    'the intent descriptor satisfies the common wire-descriptor contract',
    () {
      const ZorphyWireDescriptor<_FakeIntent> asWire = _FakeDescriptor();
      final result = asWire.fromWire(const {
        'kind': 'fake_intent',
        'nonce': 'n',
      });
      expect(result.isOk, isTrue);
      expect(result.valueOrNull?.nonce, 'n');
    },
  );
}
