// Paired asserting test for `zorphy/lib/src/migration/v3_codemod.dart`
// (AGENTS.md rule 9). The full v2 -> v3 acceptance corpus lives in
// `migrate_v3_test.dart`; this file mirrors the source's identity
// classification: what makes a class an entity root, and how a linked
// hierarchy is classified as one unit (zorphy #966).

import 'package:test/test.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

void main() {
  group('V3Codemod.entityRootsIn', () {
    test('a nullable typedef alias is not an entity root', () {
      expect(
        V3Codemod.entityRootsIn(r'''
class $Node {
  Id get id;
}

typedef Id = String?;
'''),
        isEmpty,
      );
    });

    test('a non-nullable typedef alias is an entity root', () {
      expect(
        V3Codemod.entityRootsIn(r'''
class $User {
  UserId get id;
}

typedef UserId = String;
'''),
        {r'$User'},
      );
    });

    test('a type-parameter id is not an entity root', () {
      expect(V3Codemod.entityRootsIn(r'class $P<I> { final I id; }'), isEmpty);
    });

    test('a nullable generic typedef alias is not an entity root', () {
      expect(
        V3Codemod.entityRootsIn(r'''
class $Node {
  Nullable<String> get id;
}

typedef Nullable<T> = T?;
'''),
        isEmpty,
      );
    });

    test('a generic typedef alias substitutes its argument before deciding '
        'nullability', () {
      expect(
        V3Codemod.entityRootsIn(r'''
class $Node {
  Identity<String?> get id;
}

typedef Identity<T> = T;
'''),
        isEmpty,
      );
      expect(
        V3Codemod.entityRootsIn(r'''
class $User {
  Identity<String> get id;
}

typedef Identity<T> = T;
'''),
        {r'$User'},
      );
    });
  });

  group('V3Codemod.transform hierarchy classification', () {
    test('a linked hierarchy migrates to one archetype', () {
      final out = const V3Codemod().transform(r'''
@Zorphy()
abstract class $Base {
  String? get id;
}

@Zorphy()
abstract class $Child extends $Base {
  String get id;
}
''');
      expect(out, isNot(contains('@ZorphyEntity')));
      expect('@ZorphyValue()'.allMatches(out), hasLength(2));
    });

    test('an unlinked unannotated parent does not demote the child', () {
      final out = const V3Codemod().transform(r'''
@Zorphy()
class $Child extends Base {}

class Base {
  final String id;
}
''');
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
    });

    test('a sealed base is a value member, so it demotes the hierarchy', () {
      final out = const V3Codemod().transform(r'''
@ZorphySealed
abstract class $Base {
  String get id;
}

@Zorphy()
abstract class $Child extends $Base {
  String get id;
}
''');
      expect(out, contains('@ZorphyUnion()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a hierarchy links through an unannotated intermediate', () {
      final out = const V3Codemod().transform(r'''
@Zorphy()
abstract class $Base {
  String? get id;
}

class Mid extends $Base {}

@Zorphy()
abstract class $Child extends Mid {
  String get id;
}
''');
      expect(out, isNot(contains('@ZorphyEntity')));
      expect('@ZorphyValue()'.allMatches(out), hasLength(2));
    });
  });

  group('V3Codemod.generatedArchetypeTypesIn', () {
    test('a v2 annotation yields its generated concrete name', () {
      expect(
        V3Codemod.generatedArchetypeTypesIn(r'''
@Zorphy()
abstract class $Response {}
'''),
        {'Response'},
      );
    });

    test('a v3 archetype annotation is recognised too', () {
      expect(
        V3Codemod.generatedArchetypeTypesIn(r'''
@ZorphyValue()
abstract class $Response {}
'''),
        {'Response'},
      );
    });

    test('an unannotated class contributes nothing', () {
      expect(V3Codemod.generatedArchetypeTypesIn('class Plain {}'), isEmpty);
    });
  });

  group('V3Codemod.subtypeWarningsIn', () {
    test('extends, implements and with are all reported', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          r'''
class A extends Response {}
class B implements Response {}
class C with Response {}
''',
          {'Response'},
        ),
        [
          'A is a subtype of generated archetype Response '
              '(v3 emits it as a final class)',
          'B is a subtype of generated archetype Response '
              '(v3 emits it as a final class)',
          'C is a subtype of generated archetype Response '
              '(v3 emits it as a final class)',
        ],
      );
    });

    test('an annotated class is a zorphy hierarchy member, not a warning', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          r'''
@Zorphy()
class Child extends Response {}
''',
          {'Response'},
        ),
        isEmpty,
      );
    });

    test('an unrelated supertype is not reported', () {
      expect(
        V3Codemod.subtypeWarningsIn('class Plain extends Object {}', {
          'Response',
        }),
        isEmpty,
      );
    });

    test('an unparseable file contributes no warnings', () {
      expect(V3Codemod.subtypeWarningsIn('class {', {'Response'}), isEmpty);
    });
  });
}
