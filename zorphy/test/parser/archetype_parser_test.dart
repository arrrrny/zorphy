// Paired test for lib/src/parser/archetype_parser.dart: the field-level
// annotation checkers are the ONE place the parser inspects annotation
// objects, so each checker must match the real annotation element from the
// annotation package it names.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/archetype_parser.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [source] and hands back the library element.
Future<LibraryElement> _resolve(String source) async {
  final root = Directory('test/.archetype_parser_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final element = resolved.element;
  // NOTE: do NOT dispose the collection here — classMemberBodies reads the
  // parsed library AST via the live session, which a disposed collection no
  // longer serves (it returned empty bodies). The collection is released with
  // the test's analysis context; temp fixtures are cleaned by the teardown.
  return element;
}

ClassElement _class(LibraryElement library, String name) =>
    library.classes.singleWhere((c) => c.name == name);

void main() {
  group('field-level annotation checkers (zorphy#969)', () {
    late LibraryElement library;

    setUpAll(() async {
      library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$CookieRecord {
  @ZorphyRedacted()
  String get value;
}

@ZorphyValue()
class \$Credential {
  @ZorphyRedacted()
  final String password = '';

  const \$Credential();
}

@ZorphyValue()
abstract class \$PlainRecord {
  String get visible;
}
''',
      );
    });

    test('matches the annotation on an abstract getter', () {
      final getter = _class(library, r'$CookieRecord').getters.single;
      expect(zorphyRedactedChecker.hasAnnotationOf(getter), isTrue);
    });

    test('matches the annotation on a real field', () {
      final field = _class(library, r'$Credential').fields.first;
      expect(zorphyRedactedChecker.hasAnnotationOf(field), isTrue);
    });

    test('does not match an unannotated declaration', () {
      final getter = _class(library, r'$PlainRecord').getters.single;
      expect(zorphyRedactedChecker.hasAnnotationOf(getter), isFalse);
    });
  });

  group('@ZorphyMock checker (zorphy#1073)', () {
    late LibraryElement library;

    setUpAll(() async {
      library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Mocked {
  @ZorphyMock(preset: 'email')
  String get email;
}

@ZorphyValue()
abstract class \$Plain {
  String get visible;
}
''',
      );
    });

    test('matches the annotation on a getter', () {
      final getter = _class(library, r'$Mocked').getters.single;
      expect(zorphyMockChecker.hasAnnotationOf(getter), isTrue);
    });

    test('does not match an unannotated declaration', () {
      final getter = _class(library, r'$Plain').getters.single;
      expect(zorphyMockChecker.hasAnnotationOf(getter), isFalse);
    });
  });

  group('@ZorphyIndex component reading (zorphy#996)', () {
    late LibraryElement library;

    setUpAll(() async {
      library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#sellerId, 'sku'])
abstract class \$Mixed {
  String get id;
  String get sellerId;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(42)
abstract class \$Numeric {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#sellerId)
abstract class \$Plain {
  String get id;
  String get sellerId;
}
''',
      );
    });

    test('keeps valid components and flags a non-Symbol entry', () {
      final index = ArchetypeParser.parse(_class(library, r'$Mixed'))!
          .indexes
          .single;
      expect(index.fields, ['sellerId']);
      expect(index.malformed, isTrue);
    });

    test('flags a scalar non-Symbol value with no components', () {
      final index = ArchetypeParser.parse(_class(library, r'$Numeric'))!
          .indexes
          .single;
      expect(index.fields, isEmpty);
      expect(index.malformed, isTrue);
    });

    test('a well-formed index is neither malformed nor empty', () {
      final index = ArchetypeParser.parse(_class(library, r'$Plain'))!
          .indexes
          .single;
      expect(index.fields, ['sellerId']);
      expect(index.malformed, isFalse);
    });
  });

  group('@ZorphyMock checker (zorphy#1073)', () {
    late LibraryElement library;

    setUpAll(() async {
      library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$HintedRecord {
  @ZorphyMock(preset: 'email')
  String get email;

  String get plain;
}

@ZorphyValue()
class \$MarkedRecord {
  @ZorphyMock(example: 7)
  final int count = 0;

  const \$MarkedRecord();
}
''',
      );
    });

    test('matches the annotation on an abstract getter', () {
      final getter = _class(
        library,
        r'$HintedRecord',
      ).getters.singleWhere((getter) => getter.name == 'email');
      expect(zorphyMockChecker.hasAnnotationOf(getter), isTrue);
    });

    test('matches the annotation on a real field', () {
      final field = _class(
        library,
        r'$MarkedRecord',
      ).fields.singleWhere((field) => field.name == 'count');
      expect(zorphyMockChecker.hasAnnotationOf(field), isTrue);
    });

    test('does not match an unannotated declaration', () {
      final getter = _class(
        library,
        r'$HintedRecord',
      ).getters.singleWhere((getter) => getter.name == 'plain');
      expect(zorphyMockChecker.hasAnnotationOf(getter), isFalse);
    });
  });
  group('userParam (issue #1169)', () {
    test('a field formal is flagged, a plain parameter is not', () async {
      final library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Flags {
  final String id;

  const \$Flags({required this.id, int plain = 0});
}
''',
      );
      final constructor = _class(
        library,
        r'$Flags',
      ).constructors.singleWhere((c) => c.name == 'new');
      final params = constructor.firstFragment.formalParameters
          .map(ArchetypeParser.userParam)
          .toList();
      expect(params.map((p) => p.name), ['id', 'plain']);
      expect(params.map((p) => p.isFieldFormal), [true, false]);
      expect(params.map((p) => p.isSuperFormal), [false, false]);
    });

    test('a super formal is flagged', () async {
      final library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

class \$Base {
  const \$Base({int plain = 0});
}

@ZorphyValue()
final class \$Flags extends \$Base {
  final String id;

  const \$Flags({required this.id, super.plain});
}
''',
      );
      final constructor = _class(
        library,
        r'$Flags',
      ).constructors.singleWhere((c) => c.name == 'new');
      final params = constructor.firstFragment.formalParameters
          .map(ArchetypeParser.userParam)
          .toList();
      expect(params.map((p) => p.name), ['id', 'plain']);
      expect(params.map((p) => p.isSuperFormal), [false, true]);
    });
  });

  group('@ZorphyIntent identity lowering (zorphy#1273)', () {
    late LibraryElement library;

    setUpAll(() async {
      library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target, #refreshKey])
abstract class \$ScopedIntent {
  String get target;
  String get refreshKey;
  String get requestSlots;
}

@ZorphyIntent(replaySafe: true, identity: [])
abstract class \$UnscopedIntent {
  String get target;
}

@ZorphyIntent(replaySafe: true, identity: [#target, 42])
abstract class \$MixedIntent {
  String get target;
}
''',
      );
    });

    test('a symbol list lowers in declared order', () {
      expect(
        ArchetypeParser.parse(_class(library, r'$ScopedIntent'))!
            .identityFields,
        ['target', 'refreshKey'],
      );
    });

    test('an empty identity lowers to the empty list', () {
      expect(
        ArchetypeParser.parse(_class(library, r'$UnscopedIntent'))!
            .identityFields,
        isEmpty,
      );
    });

    test('a non-symbol entry is dropped, never stringified', () {
      expect(
        ArchetypeParser.parse(_class(library, r'$MixedIntent'))!.identityFields,
        ['target'],
      );
    });
  });

  group('non-fatal diagnostics (zorphy#1269)', () {
    test(
      'a dropped unnamed redirecting factory is reported on the parser logger',
      () async {
        final library = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$Root {
  factory \$Root(int value) = \$Target;
}

@ZorphyValue()
class \$Target implements \$Root {
  @override
  final int value;
  const \$Target(this.value);
}
''',
        );
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(subscription.cancel);

        expect(
          ArchetypeParser.unionVariantFactories(_class(library, r'$Root')),
          isEmpty,
        );
        await pumpEventQueue();

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.WARNING);
        expect(record.loggerName, 'zorphy.parser');
        expect(record.message, contains('skipped unnamed redirecting factory'));
        expect(record.message, contains(r'to $Target'));
      },
    );
  });

  group('@ZorphyIndex.path (issue #1275)', () {
    test('nested paths are read into the index IR', () async {
      final library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'], name: 'byObserved')
abstract class \$PriceSnapshot {
  String get id;
}
''',
      );
      final indexes = ArchetypeParser.parse(_class(library, r'$PriceSnapshot'))!
          .indexes;
      expect(indexes, hasLength(1));
      expect(indexes.single.fields, ['current.observedAtMillis']);
      expect(indexes.single.name, 'byObserved');
      expect(indexes.single.malformed, isFalse);
    });

    test('a malformed path flags the index malformed', () async {
      final library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current..observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
}
''',
      );
      final indexes = ArchetypeParser.parse(_class(library, r'$PriceSnapshot'))!
          .indexes;
      expect(indexes.single.malformed, isTrue);
    });
  });

  group('delegates to ArchetypeResolution (zorphy#1344)', () {
    test('unionVariants / classMemberBodies / unionUserMembers reach the moved logic', () async {
      final library = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$Root {
  factory \$Root(int value) = \$Target;
  static int twice(int value) => value * 2;
}

@ZorphyValue()
class \$Target implements \$Root {
  final int value;
  \$Target(this.value);
}
''',
      );
      final root = _class(library, r'$Root');

      // The redirecting factory resolves to the variant class. The variant is
      // named `$Target` (the file's `$`-prefix convention); the raw
      // ClassElement name is what unionVariants returns and the resolver
      // consumes, so the assertion pins that real name.
      expect(
        ArchetypeParser.unionVariants(root).map((c) => c.name),
        contains(r'$Target'),
      );

      // The body map carries the static method's body.
      final bodies = ArchetypeParser.classMemberBodies(root);
      expect(bodies.keys, contains('twice'));

      // The static member is a user member; the redirecting factory is a
      // variant, not a user member.
      final members = ArchetypeParser.unionUserMembers(root, bodies);
      expect(members.map((m) => m.name), contains('twice'));
      expect(members.any((m) => m.isFactory), isFalse);
    });
  });
}
