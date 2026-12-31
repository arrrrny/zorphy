import 'package:test/test.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

/// Pairs with `lib/src/migration/v3_codemod/codemod_entity_scan.dart`
/// (AGENTS.md §3.9, issue #1118): entity discovery — the v2 annotations are
/// rewritten per linked hierarchy, commented-out annotations are ignored, and
/// generic / nullable declarations classify deterministically.
void main() {
  const codemod = V3Codemod();

  group('entity discovery', () {
    test('discovers multi-part entities and ignores commented-out @Zorphy annotations', () {
      final out = codemod.transform(r'''
@Zorphy2()
abstract class $Root {
  final String id;
}

@Zorphy2()
class $Child extends $Root {
  final int count;
}

// @Zorphy2()
class Plain {
  final int x;
}
''');
      // the hierarchy is discovered: the root keeps its principalKey, the
      // subtype inherits it and omits the redundant one (#1460).
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, contains('@ZorphyEntity()'));
      // the commented-out annotation is NOT rewritten: it survives as a comment
      // directly above `Plain`, and `Plain` gains no active archetype.
      expect(out, contains('// @Zorphy2()\nclass Plain'));
      expect(out, contains('class Plain {\n  final int x;\n}'));
      expect(out, isNot(contains('\n@Zorphy\nclass Plain')));
    });
  });

  group('generic and nullable resolution', () {
    test('resolves generic type parameters and nullable fields deterministically', () {
      final out = codemod.transform(r'''
@Zorphy2()
class $Holder {
  final String id;
  final String? nickname;
}

@Zorphy2()
class $Box<T> {
  final String id;
  final T? value;
}

@Zorphy2()
class $Wrapper<T> {
  final T? inner;
}
''');
      // a NON-generic id-bearing class is an entity carrying its key, with the
      // nullable field preserved verbatim — nullable fields resolve on entities.
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, contains('final String? nickname;'));

      // generic classes classify deterministically as values (the resolver
      // treats a bare type parameter as an unusable identity, #966), with the
      // type parameter and nullable field preserved verbatim.
      expect(out, contains('@ZorphyValue()'));
      expect(out, contains('final T? value;'));
      expect(out, contains('final T? inner;'));

      // determinism: a second pass is a no-op on the migrated output.
      expect(codemod.transform(out), out);
    });
  });
}
