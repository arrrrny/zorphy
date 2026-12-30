@Timeout(Duration(minutes: 2))
@Tags(['analyzer'])
library;

import 'dart:async';
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/session.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/archetype_parser.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _fixtureCache = <String, _LibraryFixture>{};

/// One analyzer collection for the WHOLE suite, created lazily.
///
/// `AnalysisContextCollection` is the expensive thing here: standing one up
/// costs ~50 s on a cold run, while resolving each additional library inside
/// an existing collection costs ~70 ms (measured: 8 per-fixture collections =
/// 112 s vs one shared collection = 6.6 s for the same 8 libraries, issue
/// #468). A per-fixture collection therefore made this suite cost minutes per
/// run, which is why it could not sit in the mutation sweep. One collection
/// over the fixture root resolves every fixture for the price of the first.
AnalysisContextCollection? _collection;

/// The per-process root every fixture directory lives under. Created lazily
/// so a suite that resolves nothing never touches the disk.
Directory? _fixtureRoot;

Directory get _root =>
    _fixtureRoot ??= Directory('test').createTempSync('.archetype_parser_');

class _LibraryFixture {
  _LibraryFixture(this.directory, this.library);

  final Directory directory;
  final LibraryElement library;
}

/// Disposes the shared collection and removes the whole fixture root.
///
/// Idempotent: `tearDownAll` runs once per process, but a failed creation can
/// leave the root on disk with no collection.
Future<void> _disposeFixtures() async {
  await _collection?.dispose();
  _collection = null;
  final root = _fixtureRoot;
  _fixtureRoot = null;
  if (root != null && root.existsSync()) root.deleteSync(recursive: true);
}

Future<_LibraryFixture> _createLibraryFixture(
  Map<String, String> sources,
  String libraryName,
) async {
  // A per-process unique root (issue #468): the old fixed
  // `test/.archetype_parser_tmp` was shared by every concurrent run of this
  // suite on a host, so two runs collided on one directory. `createTempSync`
  // under `test/` gives each process its own root while keeping the fixture
  // inside the package tree, where the analyzer resolves
  // `package:zorphy_annotation` via `.dart_tool/package_config.json` (a
  // system-temp root has no package config and the annotation fails to
  // resolve). The whole root is removed in `tearDownAll`, which runs even when
  // a test throws.
  final root = _root.absolute;
  final fixture = Directory(root.path).createTempSync('fixture_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/$libraryName';
  // One collection for the whole suite, rooted at the fixture PARENT so every
  // fixture directory is already inside it; see `_collection` (issue #468).
  final collection = _collection ??= AnalysisContextCollection(
    includedPaths: [root.path],
  );
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  return _LibraryFixture(fixture, resolved.element);
}

Future<T> _withLibrary<T>(
  Map<String, String> sources,
  Future<T> Function(LibraryElement library) body, {
  String libraryName = 'nodes.dart',
}) async {
  final entries = sources.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final key =
      '$libraryName\n'
      '${entries.map((entry) => '${entry.key}\n${entry.value}').join('\n---\n')}';
  if (!_fixtureCache.containsKey(key)) {
    _fixtureCache[key] = await _createLibraryFixture(sources, libraryName);
  }
  return body(_fixtureCache[key]!.library);
}

ClassElement _classNamed(LibraryElement library, String name) =>
    library.classes.singleWhere((element) => element.name == name);

void _expectBody(ZorphyMemberBody? actual, String source, bool isLambda) {
  expect(actual, isNotNull);
  expect(actual!.source, source);
  expect(actual.isLambda, isLambda);
}

void main() {
  tearDownAll(() async {
    _fixtureCache.clear();
    await _disposeFixtures();
  });

  group('ArchetypeParser annotations', () {
    test('parses every archetype and its annotation values', () async {
      const source =
          '''
$_annotationImport
@ZorphyEntity(
  principalKey: #id,
  discriminator: 'entityKind',
  explicitSubTypes: [\$Child, String],
)
abstract class \$Root {
  String get id;
}

@ZorphyState(discriminator: 'stateKind', explicitSubTypes: [\$Child])
abstract class \$Child implements \$Root {}

@ZorphyIntent(replaySafe: true, discriminator: 'intentKind')
class \$Command {}

@ZorphyValue(discriminator: 'valueKind')
class \$Value {}

@ZorphyUnion(discriminator: 'unionKind')
abstract class \$UnionRoot {}

class Plain {}
''';

      await _withLibrary({'nodes.dart': source}, (library) async {
        final root = ArchetypeParser.parse(_classNamed(library, r'$Root'))!;
        expect(root.archetype, ZorphyArchetype.entity);
        expect(root.kind, ArchetypeKind.entity);
        expect(root.principalKey, 'id');
        expect(root.isUnion, isFalse);
        expect(root.discriminator, 'entityKind');
        expect(root.replaySafe, isNull);
        expect(root.explicitSubTypes.map((type) => type.name), [
          r'$Child',
          'String',
        ]);

        final child = ArchetypeParser.parse(_classNamed(library, r'$Child'))!;
        expect(child.archetype, ZorphyArchetype.state);
        expect(child.kind, ArchetypeKind.state);
        expect(child.principalKey, isNull);
        expect(child.discriminator, 'stateKind');
        expect(child.replaySafe, isNull);
        expect(child.explicitSubTypes.single.name, r'$Child');

        final command = ArchetypeParser.parse(
          _classNamed(library, r'$Command'),
        )!;
        expect(command.archetype, ZorphyArchetype.intent);
        expect(command.kind, ArchetypeKind.intent);
        expect(command.principalKey, isNull);
        expect(command.discriminator, 'intentKind');
        expect(command.replaySafe, isTrue);
        expect(command.explicitSubTypes, isEmpty);

        final value = ArchetypeParser.parse(_classNamed(library, r'$Value'))!;
        expect(value.archetype, ZorphyArchetype.value);
        expect(value.kind, ArchetypeKind.value);
        expect(value.discriminator, 'valueKind');
        expect(value.replaySafe, isNull);

        final union = ArchetypeParser.parse(
          _classNamed(library, r'$UnionRoot'),
        )!;
        expect(union.archetype, ZorphyArchetype.union);
        expect(union.kind, ArchetypeKind.value);
        expect(union.isUnion, isTrue);
        expect(union.discriminator, 'unionKind');

        expect(ArchetypeParser.parse(_classNamed(library, 'Plain')), isNull);
      });
    });

    test(
      'reads repeated @ZorphyIndex annotations in declaration order',
      () async {
        const source =
            '''
$_annotationImport
@ZorphyEntity(principalKey: [#sellerId, #sku])
@ZorphyIndex(#price)
@ZorphyIndex([#sellerId, #sku], unique: true, name: 'identity')
abstract class \$Listing {
  String get sellerId;
  String get sku;
  double get price;
}
''';
        await _withLibrary({'nodes.dart': source}, (library) async {
          final listing = ArchetypeParser.parse(
            _classNamed(library, r'$Listing'),
          )!;
          expect(listing.indexes.map((index) => index.fields), [
            ['price'],
            ['sellerId', 'sku'],
          ]);
          expect(listing.indexes[0].unique, isFalse);
          expect(listing.indexes[0].effectiveName, 'price');
          expect(listing.indexes[1].unique, isTrue);
          expect(listing.indexes[1].name, 'identity');
          expect(listing.indexes[1].effectiveName, 'identity');
        });
      },
    );

    test('flags a scalar index component that is not a Symbol', () async {
      // `@ZorphyIndex(42)` declares no component at all: a number is neither
      // `#id` nor `[#id]`. The parser cannot throw (it runs inside a builder),
      // so it reports the shape as malformed and keeps no component, which the
      // resolver turns into ZORPHY_E007. Reading it as a component would let
      // the generator emit an index over a field named after a number.
      const source =
          '''
$_annotationImport
@ZorphyEntity(principalKey: #id)
@ZorphyIndex(42)
abstract class \$Numeric {
  String get id;
}
''';
      await _withLibrary({'nodes.dart': source}, (library) async {
        final numeric = ArchetypeParser.parse(
          _classNamed(library, r'$Numeric'),
        )!;
        final index = numeric.indexes.single;
        expect(index.fields, isEmpty);
        expect(
          index.malformed,
          isTrue,
          reason: 'a non-Symbol component is malformed, never a field name',
        );
      });
    });

    test('flags a null entry inside a list of components', () async {
      // An untyped `null` entry is the entry `isNull` describes: it has no
      // symbol type, so it is not a component, while its valid siblings still
      // are — the malformed flag is what makes the resolver reject the index.
      const source =
          '''
$_annotationImport
@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#sellerId, null, #sku])
abstract class \$NullEntry {
  String get id;
  String get sellerId;
  String get sku;
}
''';
      await _withLibrary({'nodes.dart': source}, (library) async {
        final node = ArchetypeParser.parse(
          _classNamed(library, r'$NullEntry'),
        )!;
        final index = node.indexes.single;
        expect(index.fields, ['sellerId', 'sku']);
        expect(index.malformed, isTrue);
      });
    });

    test('uses defaults and preserves false replay safety', () async {
      const source =
          '''
$_annotationImport
@ZorphyEntity()
class \$DefaultEntity {}

@ZorphyIntent(replaySafe: false)
class \$UnsafeIntent {}
''';

      await _withLibrary({'nodes.dart': source}, (library) async {
        final entity = ArchetypeParser.parse(
          _classNamed(library, r'$DefaultEntity'),
        )!;
        expect(entity.principalKey, isNull);
        expect(entity.discriminator, 'kind');
        expect(entity.explicitSubTypes, isEmpty);
        expect(entity.replaySafe, isNull);

        final intent = ArchetypeParser.parse(
          _classNamed(library, r'$UnsafeIntent'),
        )!;
        expect(intent.replaySafe, isFalse);
      });
    });

    test(
      'uses archetype detection order when multiple annotations exist',
      () async {
        const source =
            '''
$_annotationImport
@ZorphyValue()
@ZorphyEntity(principalKey: #id)
class \$Both {}
''';

        await _withLibrary({'nodes.dart': source}, (library) async {
          final declaration = ArchetypeParser.parse(
            _classNamed(library, r'$Both'),
          )!;

          expect(declaration.archetype, ZorphyArchetype.entity);
          expect(declaration.principalKey, 'id');
        });
      },
    );

    test(
      'parses an ordered COMPOSITE principalKey list (issue #843)',
      () async {
        const source =
            '''
$_annotationImport
@ZorphyEntity(principalKey: [#sellerId, #sku])
class \$CatalogItem {}

@ZorphyEntity(principalKey: #id)
class \$Scalar {}

@ZorphyEntity()
class \$Inherits {}
''';

        await _withLibrary({'nodes.dart': source}, (library) async {
          final composite = ArchetypeParser.parse(
            _classNamed(library, r'$CatalogItem'),
          )!;
          // Declaration order IS identity order — it is what every digest and
          // key map walks, so a reordering is a behavior change.
          expect(composite.principalKeyFields, ['sellerId', 'sku']);
          // The scalar projection of a composite identity is null on purpose: a
          // caller that needs ONE field must not silently get the first half.
          expect(composite.principalKey, isNull);

          final scalar = ArchetypeParser.parse(
            _classNamed(library, r'$Scalar'),
          )!;
          expect(scalar.principalKeyFields, ['id']);
          expect(scalar.principalKey, 'id');

          final absent = ArchetypeParser.parse(
            _classNamed(library, r'$Inherits'),
          )!;
          expect(absent.principalKeyFields, isEmpty);
          expect(absent.principalKey, isNull);
        });
      },
    );

    test('parses libraries immutably and skips unannotated classes', () async {
      const source =
          '''
$_annotationImport
@ZorphyValue()
class \$First {}
class Plain {}
@ZorphyState()
class \$Second {}
''';

      await _withLibrary({'nodes.dart': source}, (library) async {
        final declarations = ArchetypeParser.annotatedDeclarations(library);
        expect(declarations.map((entry) => entry.$1.name), [
          r'$First',
          r'$Second',
        ]);

        final bundle = ArchetypeParser.parseLibrary(library);
        expect(bundle.library, same(library));
        expect(bundle.declarations, hasLength(2));
        expect(
          () => bundle.declarations.add(declarations.first),
          throwsUnsupportedError,
        );
      });
    });

    test('exposes the five archetypes in detection order', () {
      expect(ZorphyArchetype.all, [
        ZorphyArchetype.entity,
        ZorphyArchetype.state,
        ZorphyArchetype.intent,
        ZorphyArchetype.value,
        ZorphyArchetype.union,
      ]);
      expect(ZorphyArchetype.all.map((archetype) => archetype.kind), [
        ArchetypeKind.entity,
        ArchetypeKind.state,
        ArchetypeKind.intent,
        ArchetypeKind.value,
        ArchetypeKind.value,
      ]);
    });

    test('recognizes the domain-bool field annotation', () async {
      const source =
          '''
$_annotationImport
class \$Domain {
  @ZorphyDomainBool()
  final bool hasError = false;
}
''';

      await _withLibrary({'nodes.dart': source}, (library) async {
        final field = _classNamed(library, r'$Domain').fields.single;

        expect(zorphyDomainBoolChecker.hasAnnotationOf(field), isTrue);
      });
    });
  });

  group('union parsing', () {
    const unionSource =
        '''
$_annotationImport
@ZorphyUnion()
abstract class \$AppFailure {
  factory \$AppFailure.network({
    required String message,
    String? traceId,
  }) = \$NetworkFailure;

  factory \$AppFailure.timeout() = \$NetworkFailure;

  factory \$AppFailure() = \$UnknownFailure;

  factory \$AppFailure.from(Object error, [StackTrace? st]) {
    return \$AppFailure.network(message: error.toString());
  }

  static String describe<T extends Object>(
    \$AppFailure failure, {
    int count = 2,
  }) =>
      failure.toString();

  String instanceMethod() => 'ignored';
}

@ZorphyValue()
class \$NetworkFailure implements \$AppFailure {
  final String message;
  final String? traceId;

  const \$NetworkFailure({required this.message, this.traceId});
}

@ZorphyValue()
class \$UnknownFailure implements \$AppFailure {}
''';

    test(
      'collects unique redirecting union variants in declaration order',
      () async {
        await _withLibrary({'nodes.dart': unionSource}, (library) async {
          final root = _classNamed(library, r'$AppFailure');
          final variants = ArchetypeParser.unionVariants(root);

          expect(variants.map((variant) => variant.name), [
            r'$NetworkFailure',
            r'$UnknownFailure',
          ]);
        });
      },
    );

    test(
      'parses named variant factories with declared parameter metadata',
      () async {
        await _withLibrary({'nodes.dart': unionSource}, (library) async {
          final factories = ArchetypeParser.unionVariantFactories(
            _classNamed(library, r'$AppFailure'),
          );

          expect(factories.map((factory) => factory.name), [
            'network',
            'timeout',
          ]);
          final network = factories.first;
          expect(network.variantClassName, r'$NetworkFailure');
          expect(network.hasDeclaredParameters, isTrue);
          expect(network.parameters.map((parameter) => parameter.name), [
            'message',
            'traceId',
          ]);
          expect(network.parameters.first.type, 'String');
          expect(network.parameters.first.isNamed, isTrue);
          expect(network.parameters.first.isRequired, isTrue);
          expect(network.parameters.last.type, 'String?');
          expect(network.parameters.last.isNamed, isTrue);
          expect(network.parameters.last.isRequired, isFalse);

          final timeout = factories.last;
          expect(timeout.variantClassName, r'$NetworkFailure');
          expect(timeout.hasDeclaredParameters, isTrue);
          expect(timeout.parameters, isEmpty);
        });
      },
    );

    test(
      'parses static methods and body factories as ordered user members',
      () async {
        await _withLibrary({'nodes.dart': unionSource}, (library) async {
          final root = _classNamed(library, r'$AppFailure');
          final bodies = ArchetypeParser.classMemberBodies(root);
          final members = ArchetypeParser.unionUserMembers(root, bodies);

          expect(members.map((member) => member.name), ['describe', 'from']);

          final describe = members.first;
          expect(describe.isFactory, isFalse);
          expect(describe.returnType, 'String');
          expect(describe.typeParameters, ['T extends Object']);
          expect(describe.parameters.map((parameter) => parameter.name), [
            'failure',
            'count',
          ]);
          expect(describe.parameters.first.type, r'$AppFailure');
          expect(describe.parameters.first.isNamed, isFalse);
          expect(describe.parameters.first.isRequired, isTrue);
          expect(describe.parameters.last.type, 'int');
          expect(describe.parameters.last.isNamed, isTrue);
          expect(describe.parameters.last.isRequired, isFalse);
          expect(describe.parameters.last.defaultValue, '2');
          expect(describe.bodySource, 'failure.toString()');
          expect(describe.bodyIsLambda, isTrue);

          final from = members.last;
          expect(from.isFactory, isTrue);
          expect(from.returnType, isNull);
          expect(from.typeParameters, isEmpty);
          expect(from.parameters.map((parameter) => parameter.name), [
            'error',
            'st',
          ]);
          expect(from.parameters.first.type, 'Object');
          expect(from.parameters.first.isOptionalPositional, isFalse);
          expect(from.parameters.last.type, 'StackTrace?');
          expect(from.parameters.last.isOptionalPositional, isTrue);
          expect(from.bodySource, contains('return \$AppFailure.network'));
          expect(from.bodyIsLambda, isFalse);
        });
      },
    );

    test('omits user members whose bodies are unavailable', () async {
      await _withLibrary({'nodes.dart': unionSource}, (library) async {
        final root = _classNamed(library, r'$AppFailure');

        expect(ArchetypeParser.unionUserMembers(root, const {}), isEmpty);
      });
    });

    test('parses an unnamed body factory as a user member', () async {
      const source =
          '''
$_annotationImport
@ZorphyUnion()
abstract class \$Other {
  factory \$Other() {
    return \$OtherVariant();
  }
}

@ZorphyValue()
class \$OtherVariant implements \$Other {}
''';

      await _withLibrary({'nodes.dart': source}, (library) async {
        final root = _classNamed(library, r'$Other');
        final bodies = ArchetypeParser.classMemberBodies(root);
        final members = ArchetypeParser.unionUserMembers(root, bodies);

        expect(bodies.keys, contains(''));
        expect(members, hasLength(1));
        expect(members.single.name, '');
        expect(members.single.isFactory, isTrue);
      });
    });

    test('omits variants that already declare fromTrusted', () async {
      const source =
          '''
$_annotationImport
@ZorphyValue()
class \$Trusted {
  \$Trusted.fromTrusted();
}

@ZorphyValue()
class \$\$Untrusted {}

@ZorphyValue()
class \$AlsoUntrusted {
  \$AlsoUntrusted.fromOther();
}
''';

      await _withLibrary({'nodes.dart': source}, (library) async {
        final untrusted = _classNamed(library, r'$$Untrusted');
        final alsoUntrusted = _classNamed(library, r'$AlsoUntrusted');
        final names = ArchetypeParser.unionVariantsWithoutFromTrusted([
          _classNamed(library, r'$Trusted'),
          untrusted,
          alsoUntrusted,
        ]);

        expect(names, {
          '${untrusted.library.uri}#${untrusted.name}',
          '${alsoUntrusted.library.uri}#${alsoUntrusted.name}',
        });
      });
    });
  });

  group('classMemberBodies', () {
    test(
      'extracts block expression empty and abstract member bodies',
      () async {
        const sources = {
          'nodes.dart':
              '''
$_annotationImport
part 'part.dart';

abstract class \$Bodies {
  String block() {
    final value = 'x';
    return value;
  }

  void emptyBlock() {}
  String expression() => 'value';
  int get abstractGetter;

  \$Bodies();
  \$Bodies.named() {}
  factory \$Bodies.create() => \$BodiesImpl;
}

class Other {
  void ignored() {}
}
''',
          'part.dart': '''
part of 'nodes.dart';

class \$PartBodies {
  void partMethod() {}
}
''',
        };

        await _withLibrary(sources, (library) async {
          final bodies = ArchetypeParser.classMemberBodies(
            _classNamed(library, r'$Bodies'),
          );

          _expectBody(
            bodies['block'],
            "final value = 'x';\nreturn value;",
            false,
          );
          _expectBody(bodies['emptyBlock'], '', false);
          _expectBody(bodies['expression'], "'value'", true);
          _expectBody(bodies['abstractGetter'], '', false);
          _expectBody(bodies[''], '', false);
          _expectBody(bodies['named'], '', false);
          _expectBody(bodies['create'], r'$BodiesImpl', true);
          expect(bodies.containsKey('ignored'), isFalse);
          expect(bodies.containsKey('partMethod'), isFalse);
        });
      },
    );

    test('returns an empty map when the class has no analysis session', () {
      expect(ArchetypeParser.classMemberBodies(_NoSessionClass()), isEmpty);
    });

    test(
      'fails closed when parsing throws or returns a non-library result',
      () async {
        const source = 'class Placeholder {}';
        await _withLibrary({'nodes.dart': source}, (library) async {
          expect(
            ArchetypeParser.classMemberBodies(
              _SessionClass(_ThrowingSession(), library),
            ),
            isEmpty,
          );
          expect(
            ArchetypeParser.classMemberBodies(
              _SessionClass(_InvalidResultSession(), library),
            ),
            isEmpty,
          );
        });
      },
    );
  });

  group('union parser defensive branches', () {
    test('ignores factories whose redirect target is not a class', () {
      final constructor = _ConstructorStub(
        isFactory: true,
        name: 'bad',
        redirectedConstructor: _ConstructorStub(
          isFactory: false,
          name: null,
          redirectedConstructor: null,
          enclosingElement: _NonClassInterfaceElement(),
        ),
      );
      final root = _ClassStub(constructors: [constructor], methods: const []);

      expect(ArchetypeParser.unionVariants(root), isEmpty);
      expect(ArchetypeParser.unionVariantFactories(root), isEmpty);
    });

    test('ignores named factories with empty names and nameless methods', () {
      final target = _ClassStub(name: r'$Target');
      final root = _ClassStub(
        constructors: [
          _ConstructorStub(
            isFactory: true,
            name: '',
            redirectedConstructor: _ConstructorStub(
              isFactory: false,
              name: null,
              redirectedConstructor: null,
              enclosingElement: target,
            ),
          ),
        ],
        methods: [
          _MethodStub(isStatic: true, name: null),
          _MethodStub(isStatic: true, name: ''),
          _MethodStub(isStatic: false, name: 'instance'),
        ],
      );

      expect(ArchetypeParser.unionVariantFactories(root), isEmpty);
      expect(
        ArchetypeParser.unionUserMembers(root, const {
          '': ZorphyMemberBody('', false),
        }),
        isEmpty,
      );
    });

    test(
      'logs the unnamed redirect it drops, naming root and target',
      () async {
        final target = _ClassStub(name: r'$Target');
        final root = _ClassStub(
          name: r'$Root',
          constructors: [
            _ConstructorStub(
              isFactory: true,
              name: 'new',
              redirectedConstructor: _ConstructorStub(
                isFactory: false,
                name: null,
                redirectedConstructor: null,
                enclosingElement: target,
              ),
            ),
          ],
          methods: const [],
        );

        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(subscription.cancel);

        expect(ArchetypeParser.unionVariantFactories(root), isEmpty);
        await pumpEventQueue();

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.WARNING);
        expect(record.loggerName, 'zorphy.parser');
        final message = record.message;
        expect(message, contains('union \$Root'));
        expect(message, contains('skipped unnamed redirecting factory'));
        expect(message, contains('to \$Target'));
        expect(message, endsWith(r'`factory $Root.new()`'));
      },
    );

    test('names an unnamed root as the literal \$ in the diagnostic', () async {
      final target = _ClassStub(name: r'$Target');
      final root = _ClassStub(
        name: null,
        constructors: [
          _ConstructorStub(
            isFactory: true,
            name: 'new',
            redirectedConstructor: _ConstructorStub(
              isFactory: false,
              name: null,
              redirectedConstructor: null,
              enclosingElement: target,
            ),
          ),
        ],
        methods: const [],
      );

      final records = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(subscription.cancel);

      expect(ArchetypeParser.unionVariantFactories(root), isEmpty);
      await pumpEventQueue();

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.WARNING);
      expect(record.loggerName, 'zorphy.parser');
      expect(record.message, contains(r'union $ — skipped'));
      expect(record.message, endsWith(r'`factory $.new()`'));
    });

    test(
      'does not log when the dropped redirect targets a nameless class',
      () async {
        final target = _ClassStub(name: null);
        final root = _ClassStub(
          name: r'$Root',
          constructors: [
            _ConstructorStub(
              isFactory: true,
              name: 'new',
              redirectedConstructor: _ConstructorStub(
                isFactory: false,
                name: null,
                redirectedConstructor: null,
                enclosingElement: target,
              ),
            ),
          ],
          methods: const [],
        );

        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(subscription.cancel);

        expect(ArchetypeParser.unionVariantFactories(root), isEmpty);
        await pumpEventQueue();

        expect(records, isEmpty);
      },
    );
  });
}

class _NoSessionClass implements ClassElement {
  @override
  AnalysisSession? get session => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SessionClass implements ClassElement {
  _SessionClass(this._session, this._library);

  final AnalysisSession _session;
  final LibraryElement _library;

  @override
  AnalysisSession get session => _session;

  @override
  LibraryElement get library => _library;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingSession implements AnalysisSession {
  @override
  SomeParsedLibraryResult getParsedLibraryByElement(LibraryElement element) {
    throw StateError('parse failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InvalidResultSession implements AnalysisSession {
  @override
  SomeParsedLibraryResult getParsedLibraryByElement(LibraryElement element) =>
      _InvalidParsedLibraryResult();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InvalidParsedLibraryResult implements SomeParsedLibraryResult {}

class _ClassStub implements ClassElement {
  _ClassStub({
    this.name,
    this.constructors = const [],
    this.methods = const [],
  });

  @override
  final String? name;

  @override
  final List<ConstructorElement> constructors;

  @override
  final List<MethodElement> methods;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ConstructorStub implements ConstructorElement {
  _ConstructorStub({
    required this.isFactory,
    required this.name,
    required this.redirectedConstructor,
    this._enclosingElement,
  });

  @override
  final bool isFactory;

  @override
  final String? name;

  @override
  final ConstructorElement? redirectedConstructor;

  final InterfaceElement? _enclosingElement;

  @override
  InterfaceElement get enclosingElement =>
      _enclosingElement ?? _NonClassInterfaceElement();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MethodStub implements MethodElement {
  _MethodStub({required this.isStatic, required this.name});

  @override
  final bool isStatic;

  @override
  final String? name;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NonClassInterfaceElement implements InterfaceElement {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
