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
}
