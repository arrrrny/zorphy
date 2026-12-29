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

    // The hierarchy walk is a worklist over `adjacency`, and its guard has to
    // be a shape whose INVERSION stops the walk instead of feeding it: the
    // negated `if (seen.add(next)) { ... }` re-pushed every visited neighbour
    // forever and grew the walk until the host ran out of memory, which is how
    // the mutation shard died on the same mutant on five runners (zorphy#1012,
    // exit 143). `timeout` pins that: a regression fails here in 5 s.
    test('a cyclic hierarchy terminates instead of growing the walk', () {
      final out = const V3Codemod().transform(r'''
@Zorphy()
abstract class $A extends $B {
  String get id;
}

@Zorphy()
abstract class $B extends $A {
  String get id;
}
''');
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect('@ZorphyEntity(principalKey: #id)'.allMatches(out), hasLength(2));
    }, timeout: const Timeout(Duration(seconds: 5)));
  });

  group('V3Codemod.generatedArchetypeTypesIn', () {
    test('a v2 annotation yields its generated concrete name', () {
      expect(
        V3Codemod.generatedArchetypeTypesIn(r"""
@Zorphy()
abstract class $Response {}
"""),
        {'Response'},
      );
    });

    test('a v3 archetype annotation is recognised too', () {
      expect(
        V3Codemod.generatedArchetypeTypesIn(r"""
@ZorphyValue()
abstract class $Response {}
"""),
        {'Response'},
      );
    });

    test('a prefixed archetype annotation is recognised', () {
      expect(
        V3Codemod.generatedArchetypeTypesIn(r"""
import 'package:zorphy/zorphy.dart' as z;

@z.ZorphyValue()
abstract class $Response {}
"""),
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
          r"""
class A extends Response {}
class B implements Response {}
class C with Response {}
""",
          {'Response'},
        ),
        [
          'A is a subtype of generated archetype Response '
              '(v3 emits it as a final or sealed class)',
          'B is a subtype of generated archetype Response '
              '(v3 emits it as a final or sealed class)',
          'C is a subtype of generated archetype Response '
              '(v3 emits it as a final or sealed class)',
        ],
      );
    });

    test('an annotated class is a zorphy hierarchy member, not a warning', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          r"""
@Zorphy()
class Child extends Response {}
""",
          {'Response'},
        ),
        isEmpty,
      );
    });

    test('a prefixed annotation marks a hierarchy member', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          r"""
import 'package:zorphy/zorphy.dart' as z;

@z.Zorphy()
class Child extends Response {}
""",
          {'Response'},
        ),
        isEmpty,
      );
    });

    test('a class type alias is reported', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          'abstract class Streamed = Object with M implements Response;',
          {'Response'},
        ),
        [
          'Streamed is a subtype of generated archetype Response '
              '(v3 emits it as a final or sealed class)',
        ],
      );
    });

    test('an enum and a mixin are reported', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          r"""
enum E implements Response { a }
mixin M implements Response {}
""",
          {'Response'},
        ),
        [
          'E is a subtype of generated archetype Response '
              '(v3 emits it as a final or sealed class)',
          'M is a subtype of generated archetype Response '
              '(v3 emits it as a final or sealed class)',
        ],
      );
    });

    test('a typedef alias of a generated supertype is reported', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          r"""
typedef ResponseAlias = Response;
class Streamed extends ResponseAlias {}
""",
          {'Response'},
        ),
        [
          'Streamed is a subtype of generated archetype Response '
              '(v3 emits it as a final or sealed class)',
        ],
      );
    });

    test('a typedef cycle terminates without a warning', () {
      expect(
        V3Codemod.subtypeWarningsIn(
          r"""
typedef A = B;
typedef B = A;
class X extends A {}
""",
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

    test('a subtype diagnostic carries the 1-based line and column of the '
        'declaration', () {
      const source = '// header\n\nclass Leaf extends Response {}\n';
      final diagnostics = V3Codemod.subtypeDiagnosticsIn(source, {'Response'});
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.typeName, 'Leaf');
      expect(diagnostics.single.line, 3);
      expect(diagnostics.single.column, 1);
    });
  });

  group('V3Codemod.archetypeFactsIn', () {
    test('records generated, intent and annotated supertype facts', () {
      final facts = V3Codemod.archetypeFactsIn(r"""
import 'response.dart';

@ZorphyValue()
abstract class $Response {}

@ZorphyIntent()
class $InspectIntent extends $Response {}
""");
      expect(facts.generatedTypes, {'Response', 'InspectIntent'});
      expect(facts.intentTypes, {'InspectIntent'});
      expect(facts.annotatedSuperTypes, {'Response'});
      expect(facts.importedUris, ['response.dart']);
    });

    test('records part links and ordinary declarations', () {
      final facts = V3Codemod.archetypeFactsIn(r"""
part 'streamed.dart';

class Response {}
""");
      expect(facts.partUris, ['streamed.dart']);
      expect(facts.declaredTypes, contains('Response'));
      expect(facts.generatedTypes, isEmpty);
      expect(facts.annotatedSuperTypes, isEmpty);
    });

    test('an unparseable file contributes empty facts', () {
      final facts = V3Codemod.archetypeFactsIn('class {');
      expect(facts.generatedTypes, isEmpty);
      expect(facts.importedUris, isEmpty);
      expect(facts.partUris, isEmpty);
    });
  });

  group('V3Codemod.transform @JsonKey bridge (#1069)', () {
    test(
      'a v2 Zorphy field @JsonKey(name:) becomes @ZorphyField(wireName:)',
      () {
        final out = const V3Codemod().transform(r'''
@Zorphy2()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
        expect(out, contains("@ZorphyField(wireName: 'user_name')"));
        expect(out, isNot(contains('@JsonKey')));
        // No @JsonKey survives, so the json_annotation import is not owed.
        expect(out, isNot(contains('import ')));
      },
    );

    test('a v3 archetype field is rewritten too', () {
      final out = const V3Codemod().transform(r'''
@ZorphyEntity(principalKey: #id)
class $User {
  final String id;
  @JsonKey(name: 'created_at')
  final DateTime createdAt;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'created_at')"));
      expect(out, isNot(contains('@JsonKey')));
    });

    test('ignore: is carried over', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  @JsonKey(name: 'secret', ignore: true)
  final String secret;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'secret', ignore: true)"));
    });

    test('an unsupported @JsonKey option is dropped and flagged', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  @JsonKey(name: 'name', defaultValue: 'anon')
  final String name;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'name')"));
      expect(
        out,
        contains(
          '// TODO(zorphy-migrate): @JsonKey option(s) not supported by '
          '@ZorphyField: defaultValue',
        ),
      );
      expect(out, isNot(contains('@JsonKey(')));
      expect(out, isNot(contains("defaultValue: 'anon'")));
    });

    test('a remaining non-Zorphy @JsonKey gains the explicit import', () {
      final out = const V3Codemod().transform(r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@Zorphy2()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}

class Plain {
  @JsonKey(name: 'plain_name')
  final String plain;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'user_name')"));
      expect(out, contains("@JsonKey(name: 'plain_name')"));
      expect(
        out,
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
      expect(
        out.indexOf("import 'package:json_annotation/json_annotation.dart';"),
        lessThan(out.indexOf("import 'package:zorphy_annotation/")),
      );
    });

    test('an existing json_annotation import is not duplicated', () {
      final out = const V3Codemod().transform(r'''
import 'package:json_annotation/json_annotation.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

@Zorphy2()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}

class Plain {
  @JsonKey(name: 'plain_name')
  final String plain;
}
''');
      expect(
        RegExp("import 'package:json_annotation/json_annotation.dart';")
            .allMatches(out),
        hasLength(1),
      );
    });

    test('a non-Zorphy file stays byte-for-byte unchanged', () {
      const source = '''
import 'package:json_annotation/json_annotation.dart';

class Plain {
  @JsonKey(name: 'p')
  final String p;
}
''';
      expect(const V3Codemod().transform(source), source);
    });

    test('the ZorphyField annotation mirrors the archetype import prefix', () {
      final out = const V3Codemod().transform(r'''
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

@z.Zorphy2()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(out, contains("@z.ZorphyField(wireName: 'user_name')"));
    });

    test('a constructor parameter @JsonKey is rewritten', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  $User({@JsonKey(name: 'user_name') required this.name});

  final String name;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'user_name')"));
      expect(out, isNot(contains('@JsonKey')));
    });

    test('a bare @JsonKey becomes a bare @ZorphyField', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  @JsonKey()
  final String name;
}
''');
      expect(out, contains('@ZorphyField()'));
      expect(out, isNot(contains('@JsonKey')));
    });

    test('an unrelated member annotation is left alone', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  @override
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(out, contains('@override'));
      expect(out, contains("@ZorphyField(wireName: 'user_name')"));
    });

    test('a getter @JsonKey is rewritten', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  @JsonKey(name: 'user_name')
  String get name => 'x';
}
''');
      expect(out, contains("@ZorphyField(wireName: 'user_name')"));
      expect(out, isNot(contains('@JsonKey')));
    });

    test('the import keeps dart:, package: and relative order', () {
      final out = const V3Codemod().transform(r'''
import 'dart:async';
import 'local.dart';

@ZorphyValue()
class $User {
  final String name;
}

class Plain {
  @JsonKey(name: 'p')
  final String p;
}
''');
      expect(
        out,
        contains(
          "import 'dart:async';\n"
          "import 'package:json_annotation/json_annotation.dart';\n"
          "import 'local.dart';\n",
        ),
      );
    });

    test('a library directive anchors the import when there is no import', () {
      final out = const V3Codemod().transform(r'''
library;

@ZorphyValue()
class $User {
  final String name;
}

class Plain {
  @JsonKey(name: 'p')
  final String p;
}
''');
      expect(
        out,
        startsWith(
          "library;\n"
          "import 'package:json_annotation/json_annotation.dart';\n",
        ),
      );
    });

    test('a positional @JsonKey argument is dropped and flagged', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  @JsonKey(includeIfNull)
  final String name;
}
''');
      expect(out, contains('@ZorphyField()'));
      expect(
        out,
        contains(
          '// TODO(zorphy-migrate): @JsonKey option(s) not supported by '
          '@ZorphyField: includeIfNull',
        ),
      );
    });

    test('a part file never gains an import directive', () {
      final out = const V3Codemod().transform(r'''
part of 'user.dart';

@ZorphyValue()
class $User {
  final String name;
}

class Plain {
  @JsonKey(name: 'p')
  final String p;
}
''');
      expect(out, contains("part of 'user.dart';"));
      expect(out, isNot(matches(RegExp(r'^import ', multiLine: true))));
      expect(out, contains("@JsonKey(name: 'p')"));
    });

    test('a part file with a surviving @JsonKey names the import its library needs', () {
      final out = const V3Codemod().transform(r'''
part of 'user.dart';

class Plain {
  @JsonKey(name: 'p')
  final String p;
}
''');
      expect(
        out,
        contains(
          "part of 'user.dart';\n"
          '// TODO(zorphy-migrate): add '
          "import 'package:json_annotation/json_annotation.dart'; "
          'to the library that owns this part (zorphy#1069).\n',
        ),
      );
      expect(out, isNot(matches(RegExp(r'^import ', multiLine: true))));
    });

    test('a part file whose @JsonKey was fully bridged gains no TODO', () {
      final out = const V3Codemod().transform(r'''
part of 'user.dart';

@ZorphyValue()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'user_name')"));
      expect(out, isNot(contains('TODO(zorphy-migrate)')));
    });

    test('the import is inserted first when the file has no directives', () {
      final out = const V3Codemod().transform(r'''
@ZorphyValue()
class $User {
  final String name;
}

class Plain {
  @JsonKey(name: 'p')
  final String p;
}
''');
      expect(
        out,
        startsWith("import 'package:json_annotation/json_annotation.dart';\n"),
      );
    });

    test('the import is inserted below a leading header comment', () {
      final out = const V3Codemod().transform(r'''
// Copyright 2026, arrrrny.
// Licensed under the MIT license.

@ZorphyValue()
class $User {
  final String name;
}

class Plain {
  @JsonKey(name: 'p')
  final String p;
}
''');
      expect(
        out,
        startsWith(
          '// Copyright 2026, arrrrny.\n'
          '// Licensed under the MIT license.\n'
          "import 'package:json_annotation/json_annotation.dart';\n",
        ),
      );
    });

    test('an import left unused by the bridge is removed', () {
      final out = const V3Codemod().transform(r'''
import 'package:json_annotation/json_annotation.dart';

@Zorphy2()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(out, isNot(contains('@JsonKey')));
      expect(out, isNot(contains('json_annotation')));
    });

    test('removing the import keeps the surrounding import lines', () {
      final out = const V3Codemod().transform(r'''
import 'dart:async';
import 'package:json_annotation/json_annotation.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

@Zorphy2()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(
        out,
        contains(
          "import 'dart:async';\n"
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n",
        ),
      );
      expect(out, isNot(contains('json_annotation')));
    });

    test('the import is kept while another json_annotation symbol is used', () {
      final out = const V3Codemod().transform(r'''
import 'package:json_annotation/json_annotation.dart';

@Zorphy2()
@JsonSerializable()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(out, isNot(contains('@JsonKey')));
      expect(
        out,
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
    });

    test('a prefixed json_annotation import is never removed', () {
      final out = const V3Codemod().transform(r'''
import 'package:json_annotation/json_annotation.dart' as json;

@Zorphy2()
class $User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(out, isNot(contains('@JsonKey')));
      expect(
        out,
        contains(
          "import 'package:json_annotation/json_annotation.dart' as json;",
        ),
      );
    });
  });

  group('V3Codemod.resolvePartImports', () {
    const todo =
        "// TODO(zorphy-migrate): add import "
        "'package:json_annotation/json_annotation.dart'; to the library that "
        'owns this part (zorphy#1069).';

    const partWithJsonKey =
        '''
part of 'user.dart';

@Zorphy2()
class \$User {}

@JsonKey(name: 'top')
const top = 1;
$todo
''';

    const library = '''
import 'package:zorphy/zorphy.dart';

part 'user.zorphy.dart';
''';

    test('moves the import into the owning library and drops the TODO', () {
      final out = V3Codemod.resolvePartImports({
        'lib/user.dart': library,
        'lib/user.zorphy.dart': partWithJsonKey,
      });

      expect(
        out['lib/user.dart'],
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
      expect(
        out['lib/user.zorphy.dart'],
        isNot(contains('TODO(zorphy-migrate)')),
      );
    });

    test('inserts the import in sorted order', () {
      final out = V3Codemod.resolvePartImports({
        'lib/user.dart': library,
        'lib/user.zorphy.dart': partWithJsonKey,
      });
      final source = out['lib/user.dart']!;
      expect(
        source.indexOf('json_annotation'),
        lessThan(source.indexOf('package:zorphy/zorphy.dart')),
      );
    });

    test('never duplicates an existing import', () {
      final out = V3Codemod.resolvePartImports({
        'lib/user.dart':
            "import 'package:json_annotation/json_annotation.dart';\n"
            "$library",
        'lib/user.zorphy.dart': partWithJsonKey,
      });
      expect(
        RegExp(
          r"^import 'package:json_annotation/json_annotation\.dart';",
          multiLine: true,
        ).allMatches(out['lib/user.dart']!).length,
        1,
      );
    });

    test('a package: part keeps its TODO (library outside the tree)', () {
      final out = V3Codemod.resolvePartImports({
        'lib/user.zorphy.dart':
            "part of 'package:other/user.dart';\n"
            '@Zorphy2() class \$User { @JsonKey(name: "n") final String n; }\n'
            '$todo\n',
      });
      expect(out['lib/user.zorphy.dart'], contains('TODO(zorphy-migrate)'));
    });

    test('a named part keeps its TODO', () {
      final out = V3Codemod.resolvePartImports({
        'lib/user.zorphy.dart':
            'part of user;\n'
            '@Zorphy2() class \$User { @JsonKey(name: "n") final String n; }\n'
            '$todo\n',
      });
      expect(out['lib/user.zorphy.dart'], contains('TODO(zorphy-migrate)'));
    });

    test('a part whose library is not among the sources keeps its TODO', () {
      final out = V3Codemod.resolvePartImports({
        'lib/user.zorphy.dart': partWithJsonKey,
      });
      expect(out['lib/user.zorphy.dart'], contains('TODO(zorphy-migrate)'));
    });

    test('a nested part library keeps the TODO (a part cannot import)', () {
      const nestedPart =
          "part of 'a.dart';\n"
          '@Zorphy2() class \$User { @JsonKey(name: "n") final String n; }\n'
          '$todo\n';
      final out = V3Codemod.resolvePartImports({
        'lib/a.dart': "part of 'b.dart';\n",
        'lib/b.dart': "part 'a.dart';\n",
        'lib/user.zorphy.dart': nestedPart,
      });
      expect(out['lib/user.zorphy.dart'], contains('TODO(zorphy-migrate)'));
      expect(out['lib/a.dart'], "part of 'b.dart';\n");
    });

    test('a part without @JsonKey is untouched', () {
      const part = "part of 'user.dart';\nclass A {}\n";
      final out = V3Codemod.resolvePartImports({
        'lib/user.dart': library,
        'lib/user.zorphy.dart': part,
      });
      expect(out['lib/user.dart'], library);
      expect(out['lib/user.zorphy.dart'], part);
    });

    test('is idempotent', () {
      final once = V3Codemod.resolvePartImports({
        'lib/user.dart': library,
        'lib/user.zorphy.dart': partWithJsonKey,
      });
      expect(V3Codemod.resolvePartImports(once), once);
    });
  });
}
