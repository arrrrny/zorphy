// Paired test for lib/src/archetypes.dart: the field-level annotations are
// const, parameterless markers exported from the barrel.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// A declaration annotated the way a consumer writes it: the marker must be
/// applicable to a getter, a real field and a constructor parameter.
class _Probe {
  @ZorphyRedacted()
  String get secret => '';

  @ZorphyRedacted()
  final String password = '';

  final String token;

  const _Probe({@ZorphyRedacted() this.token = ''});
}

void main() {
  group('@ZorphyRedacted (zorphy#969)', () {
    test('is a const marker with no configuration', () {
      const marker = ZorphyRedacted();
      expect(marker, isA<ZorphyRedacted>());
    });

    test('annotates a getter, a field and a parameter', () {
      // The annotation is legal on every declaration form a sensitive value
      // takes; this compiles only while it stays a class-target annotation
      // usable on members.
      expect(const _Probe(token: 't'), isA<_Probe>());
    });
  });

  // Issue #1273: the intent may narrow its durable identity to a declared
  // field subset instead of hashing every payload field.
  group('@ZorphyIntent identity (zorphy#1273)', () {
    test('is absent by default and declarable as symbols', () {
      expect(const ZorphyIntent(replaySafe: true).identity, isNull);
      const scoped = ZorphyIntent(
        replaySafe: true,
        identity: [#target, #refreshKey],
      );
      expect(scoped.identity, [#target, #refreshKey]);
    });

    test('annotates a class the way a consumer writes it', () {
      expect(_ScopedIntent(), isA<_ScopedIntent>());
    });

    test('an empty principalKey list is rejected (issue #1462)', () {
      final entity = ZorphyEntity(principalKey: <Symbol>[]);
      expect(
        () => entity.principalKeyComponents,
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}

@ZorphyIntent(replaySafe: true, identity: [#target])
class _ScopedIntent {
  final String target = '';
  final List<String> requestSlots = const [];
}
