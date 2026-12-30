@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/archetype_parser.dart';
import 'package:zorphy/src/parser/bare_identifier.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

// Fewer, richer fixture LIBRARIES keep the analyzer-backed suite cheap: every
// mutant re-runs this file, so each resolved library costs sweep minutes.
const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Trees, inheritance flow, unannotated intermediates, and the clean graph.
const _treeSource =
    '''
$_annotationImport
@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$Account {
  String get id;
  String get label;
}

@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$NamedAccount implements \$Account {}

@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
class \$UserAccount implements \$NamedAccount {
  @override
  final String id;
  @override
  final String label;
  const \$UserAccount(this.id, this.label);
}

@ZorphyState(discriminator: 'kind')
abstract class \$Shape {}

@ZorphyState(discriminator: 'kind')
class \$Circle implements \$Shape {}

@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$E {
  String get id;
}

@ZorphyEntity(discriminator: 'otherKind')
class \$ESub implements \$E {
  @override
  final String id = 'x';
}

@ZorphyIntent(replaySafe: true, discriminator: 'intentKind')
abstract class \$I {}

// zorphy#844: an intent may DECLARE its identity name; the class name is the
// default.
@ZorphyIntent(replaySafe: true, name: 'refreshListings', discriminator: 'kind')
abstract class \$RenamedIntent {}

@ZorphyIntent(discriminator: 'ignored')
class \$ISub implements \$I {}

@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$Ok {
  int get id;
}

@ZorphyEntity()
class \$OkChild implements \$Ok {
  @override
  final int id = 1;
}

@ZorphyState(discriminator: 'kind')
abstract class \$A {}

abstract class \$M implements \$A {}

@ZorphyState(discriminator: 'kind')
class \$B implements \$M {}
''';

/// The field zoo: getters, fields, enums, defaults, and generics.
const _fieldsSource =
    '''
$_annotationImport
enum AccountTier { basic, pro, enterprise }

@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$Order {
  final String id;
  int count;
  static String kind = 'order';
  String? note;
  @ZorphyDomainBool()
  final bool archived;
  // Body-less payload getters: a body-carrying getter is COMPUTED now (#1452),
  // so the payload members must be genuine stored fields (body-less getters).
  bool get paid;
  @ZorphyDomainBool()
  bool get synced;
  AccountTier get tier;
  List<AccountTier> get tierHistory;
  List<List<AccountTier>> get tierMatrix;
  Map<String, AccountTier> get tierByOwner;
  List<String> get tags;
  const \$Order(
    this.id, {
    this.count = 0,
    this.note = 'none',
    this.archived = false,
  });
}

@ZorphyValue(discriminator: 'kind')
class \$Two {
  final String code;
  const \$Two(this.code);
  const \$Two.alt([this.code = 'first']);
}

@ZorphyValue(discriminator: 'kind')
class \$Box<T extends Object> {
  final T value;
  const \$Box(this.value);
}
''';

/// E001/E002/E003 variants and the snake-case naming roots.
const _mixSource =
    '''
$_annotationImport
@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$R {
  String get id;
}

@ZorphyState(discriminator: 'kind')
class \$S implements \$R {}

@ZorphyIntent(discriminator: 'kind')
class \$I2 implements \$R {}

@ZorphyIntent(replaySafe: true, discriminator: 'kind2')
abstract class \$Y implements \$R {}

@ZorphyState(discriminator: 'kind')
class \$X implements \$Y {}

@ZorphyEntity(discriminator: 'entityKind')
abstract class \$NoKey {}

@ZorphyEntity(principalKey: #missing, discriminator: 'entityKind')
abstract class \$BadKey {
  String get id;
}

@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$NullKey {
  String? get id;
}

@ZorphyEntity(principalKey: #id, discriminator: 'entityKind')
abstract class \$BoolKey {
  bool get id;
}

@ZorphyEntity(principalKey: [#id, #id], discriminator: 'entityKind')
abstract class \$DupKey {
  String get id;
}

@ZorphyState(discriminator: 'kind')
abstract class \$RootD {}

@ZorphyState()
class \$UiNode implements \$RootD {}

@ZorphyState()
class \$Ui_Node implements \$RootD {}

@ZorphyIntent(replaySafe: true, name: '', discriminator: 'intentKind')
abstract class \$EmptyNamedIntent {}

@ZorphyIntent(replaySafe: true, name: 'shared', discriminator: 'intentKind')
abstract class \$SharedRootIntent {}

@ZorphyIntent(replaySafe: true, name: 'shared', discriminator: 'intentKind')
abstract class \$SharedLeafIntent implements \$SharedRootIntent {}

@ZorphyValue(discriminator: 'kind')
class \$ZfaButtonNode {}

@ZorphyValue(discriminator: 'kind')
abstract class Unprefixed {}
''';

/// Intent payload E004/E005 and the canonical allowlist.
const _intentSource =
    '''
$_annotationImport
class WeirdRef {}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$Base {
  DateTime get stamp;
  WeirdRef get payload;
}

@ZorphyIntent()
class \$Leaf implements \$Base {
  @override
  final DateTime stamp = DateTime(2020);
  @override
  final WeirdRef payload = WeirdRef();
  @override
  final Map<String, Object?> ok = const {};
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$Tagged {
  // Body-less payload getter: a body-carrying getter is COMPUTED now (#1452),
  // so the discriminator field must be a genuine field to be seen/checked.
  String get kind;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$Safe {
  bool get flag;
  int get n;
  double get d;
  num get nn;
  String get s;
  Map<String, Object?> get m;
  List<String> get ls;
}

// The top type and raw collections are NOT canonical (#1287 review): an
// intent field typed `Object`/`dynamic`/raw `Map`/`List` has no wire form, so
// it is rejected exactly as `canonical_json.dart` rejects it. Body-less getters
// so they are fields under #1452 and the E004/unconstrained check sees them.
@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$Unsafe {
  Object get o;
  Object? get onull;
  dynamic get dyn;
  Map get raw;
  List get l;
}
''';

/// #600 — the `@ZorphyIntent` command-payload allowlist: scalars, `DateTime`,
/// `Duration`, `Uri`, enums, a locally declared `@ZorphyValue` DTO,
/// `ZorphyPatch<StandaloneEntity>`, and `List`/`Map<String, V>` of those are
/// accepted; a raw `@ZorphyEntity` is fail-closed, and so are the shapes with
/// no boundary wire codec (`dynamic`, `Set`/`Iterable`, nested collections,
/// generic/hierarchy-leaf patches, imported values) — issue #606 review
/// narrowed the allowlist to exactly what the boundary codec round-trips.
const _commandIntentSource =
    '''
$_annotationImport
enum Tier { free, pro }

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String get id;
  String get name;
}

@ZorphyValue(discriminator: 'kind')
abstract class \$CommandData {
  String get note;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$AddProduct {
  ZorphyPatch<\$Product>? get patch;
  \$CommandData? get data;
  DateTime? get at;
  Duration? get ttl;
  Uri? get link;
  Tier? get tier;
  List<\$CommandData>? get history;
}

@ZorphyIntent(replaySafe: false, discriminator: 'kind')
abstract class \$BadProduct {
  \$Product? get product;
}
''';

/// #606 review — the shapes the allowlist now fail-closes on: each has no
/// boundary wire codec, so accepting it would pass generation then break a
/// JSON replay or `intentDigest()`.
const _rejectedCommandSource =
    '''
$_annotationImport
enum Tier { free, pro }

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String get id;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Child extends \$Product {
  String get extra;
}

@ZorphyValue(discriminator: 'kind')
abstract class \$CommandData {
  String get note;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$RejectDynamic {
  dynamic get value;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$RejectIterable {
  Iterable<String>? get items;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$RejectSet {
  Set<String>? get tags;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$RejectNestedList {
  List<List<DateTime>>? get matrix;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$RejectLeafPatch {
  ZorphyPatch<\$Child>? get patch;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$RejectMap {
  Map<String, Set<String>>? get ttl;
}

@ZorphyValue(discriminator: 'kind')
abstract class \$LocalValueWithSet {
  Set<String>? get ttl;
}

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$RejectLocalValueSet {
  \$LocalValueWithSet? get payload;
}
''';

/// A second library that declares a `@ZorphyValue` the intent library imports:
/// the resolver must reject the imported value (no codec metadata in the
/// composer's `knownNodes`) — issue #606 review.
const _importedValueSource =
    '''
$_annotationImport
@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  String get note;
}
''';

const _importingIntentSource =
    '''
$_annotationImport
import 'values.dart';

@ZorphyIntent(replaySafe: true, discriminator: 'kind')
abstract class \$UsesImported {
  \$ImportedData? get data;
}
''';

/// Unions: redirecting variants, stray edges, own-root, and non-union shapes.
const _unionSource =
    '''
$_annotationImport
@ZorphyUnion(discriminator: 'failureKind')
abstract class \$AppFailure {
  factory \$AppFailure.network(String host) = \$NetworkFailure;
  factory \$AppFailure.timeout(int seconds) = \$TimeoutFailure;
  factory \$AppFailure.stray() = \$Stray;
  factory \$AppFailure.custom(String label) {
    return \$NetworkFailure(label);
  }
  static int tally(\$AppFailure f) => 1;
}

class \$NetworkFailure implements \$AppFailure {
  final String host;
  const \$NetworkFailure(this.host);
  \$NetworkFailure.fromTrusted(this.host);
}

class \$TimeoutFailure {
  final int seconds;
  const \$TimeoutFailure(this.seconds);
}

@ZorphyState(discriminator: 'stateKind')
abstract class \$OtherRoot {}

class \$Stray implements \$OtherRoot, \$AppFailure {
  const \$Stray();
}

@ZorphyUnion(discriminator: 'ownKind')
abstract class \$OU {
  factory \$OU.ov() = \$OV;
}

class \$OV implements \$OU {
  const \$OV();
}

abstract class \$PlainU {
  factory \$PlainU.one() = \$OneImpl;
}

class \$OneImpl implements \$PlainU {
  const \$OneImpl();
}
''';

/// One entity root per index guard the resolver owns (issue #996): a valid
/// index, an undeclared component, a repeated component, an empty index, a
/// non-symbol component, and an index declared below the entity root.
const _indexSource =
    '''
$_annotationImport

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#id)
abstract class \$CleanRoot {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#missing)
abstract class \$UnknownFieldRoot {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#id, #id])
abstract class \$DuplicateRoot {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([])
abstract class \$EmptyIndexRoot {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(42)
abstract class \$MalformedRoot {
  String get id;
}

@ZorphyEntity(principalKey: #id)
abstract class \$IndexBase {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#id)
abstract class \$IndexChild implements \$IndexBase {}
''';

/// The generic-interface intent guard (ZORPHY_E006): an interface that names
/// the intent's OWN type parameter is dropped only when it declares members;
/// a marker interface is safe, and the parameter is found through nested type
/// arguments too.
const _interfaceSource =
    '''
$_annotationImport

abstract class Holder<T> {
  T get value;
}

abstract class Marker<T> {}

@ZorphyIntent(replaySafe: true)
abstract class \$HolderIntent<T> implements Holder<T> {}

@ZorphyIntent(replaySafe: true)
abstract class \$MarkerIntent<T> implements Marker<T> {}

@ZorphyIntent(replaySafe: true)
abstract class \$NestedIntent<T> implements Holder<List<T>> {}
''';

/// A prefixed interface: the emitted clause must keep `k.Contract`, the only
/// spelling in scope in the declaration library (the analyzer displays it as
/// the bare `Contract`).
const _contractSource = '''
abstract class Contract {}
''';

const _prefixedIntentSource = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart' as k;

@ZorphyIntent(replaySafe: true)
abstract class \$PrefixedIntent implements k.Contract {}
''';

final _fixtureCache = <String, _LibraryFixture>{};

class _LibraryFixture {
  _LibraryFixture(this.directory, this.collection, this.libraries);

  final Directory directory;
  final AnalysisContextCollection collection;
  final Map<String, LibraryElement> libraries;

  Future<void> dispose() async {
    await collection.dispose();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}

Future<_LibraryFixture> _createLibraryFixture(
  Map<String, String> sources,
) async {
  final root = Directory('test/.hierarchy_resolver_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(entry.value);
  }
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final libraries = <String, LibraryElement>{};
  for (final entry in sources.entries) {
    final path = '${fixture.path}/${entry.key}';
    final resolved =
        await collection
                .contextFor(path)
                .currentSession
                .getResolvedLibrary(path)
            as ResolvedLibraryResult;
    libraries[entry.key] = resolved.element;
  }
  return _LibraryFixture(fixture, collection, libraries);
}

Future<T> _withLibrary<T>(
  Map<String, String> sources,
  Future<T> Function(LibraryElement library) body,
) => _withLibraries(sources, (libs) => body(libs.values.first));

Future<T> _withLibraries<T>(
  Map<String, String> sources,
  Future<T> Function(Map<String, LibraryElement> libraries) body,
) async {
  final entries = sources.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final key = entries
      .map((entry) => '${entry.key}\n${entry.value}')
      .join('\n---\n');
  if (!_fixtureCache.containsKey(key)) {
    _fixtureCache[key] = await _createLibraryFixture(sources);
  }
  return body(_fixtureCache[key]!.libraries);
}

ClassElement _classNamed(LibraryElement library, String name) =>
    library.classes.singleWhere((element) => element.name == name);

ZorphyNodeIr _root(PolymorphicIr ir, String clean) =>
    ir.roots.firstWhere((node) => node.cleanName == clean);

ZorphyNodeIr _descendant(PolymorphicIr ir, String clean) {
  for (final node in ir.nodes.values) {
    if (node.cleanName == clean) return node;
  }
  throw StateError('no node $clean among ${ir.nodes.keys.toList()}');
}

List<ZorphyDiagnostic> _diags(PolymorphicIr ir, ZorphyDiagnosticCode code) =>
    ir.diagnostics.where((d) => d.code == code).toList();

void main() {
  tearDownAll(() async {
    for (final fixture in _fixtureCache.values) {
      await fixture.dispose();
    }
    _fixtureCache.clear();
    final root = Directory('test/.hierarchy_resolver_tmp');
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('entry points', () {
    test(
      'a library without archetype classes resolves to the empty IR',
      () async {
        const source = '${_annotationImport}class Plain {}\n';
        await _withLibrary({'plain_lib.dart': source}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          expect(identical(ir, PolymorphicIr.empty), isTrue);
          expect(ir.roots, isEmpty);
          expect(ir.nodes, isEmpty);
          expect(ir.diagnostics, isEmpty);
        });
      },
    );

    test("resolveClass resolves the class's own library graph", () async {
      await _withLibrary({'tree.dart': _treeSource}, (library) async {
        final ir = HierarchyResolver.resolveClass(
          _classNamed(library, r'$Circle'),
        );
        expect(_root(ir, 'Shape').directSubTypes.map((n) => n.cleanName), [
          'Circle',
        ]);
      });
    });

    test('resolveLibraries merges two libraries into one graph', () async {
      const base =
          '''
$_annotationImport
@ZorphyState(discriminator: 'kind')
abstract class \$Base2 {}
''';
      const child = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'base.dart';
@ZorphyState(discriminator: 'kind')
class \$Derived implements \$Base2 {}
''';
      await _withLibraries({'base.dart': base, 'child.dart': child}, (
        libraries,
      ) async {
        final ir = HierarchyResolver.resolveLibraries([
          libraries['base.dart']!,
          libraries['child.dart']!,
        ]);
        final root = ir.roots.single;
        expect(root.cleanName, 'Base2');
        expect(root.allConcreteLeaves.map((n) => n.cleanName), ['Derived']);
        expect(ir.nodes.keys.any((key) => key.endsWith('#\$Derived')), isTrue);
      });
    });

    test('pre-parsed libraries are honored instead of re-parsing', () async {
      await _withLibrary({'tree.dart': _treeSource}, (library) async {
        final parsed = ArchetypeParser.parseLibrary(library);
        expect(parsed.declarations, hasLength(14));
        final wired = HierarchyResolver.resolveLibraries(
          [library],
          parsedLibraries: {library: parsed},
        );
        expect(_root(wired, 'Account').className, r'$Account');

        // The SAME library pre-parsed as empty resolves to the empty IR —
        // proof the supplied map is consulted rather than the reparse branch.
        final skipped = HierarchyResolver.resolveLibraries(
          [library],
          parsedLibraries: {
            library: ArchetypeLibraryIr(
              library: library,
              declarations: const [],
            ),
          },
        );
        expect(identical(skipped, PolymorphicIr.empty), isTrue);
      });
    });
  });

  group('graph wiring', () {
    test(
      'a three-level tree links each node to its NEAREST ancestor',
      () async {
        await _withLibrary({'tree.dart': _treeSource}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final root = _root(ir, 'Account');
          expect(root.className, r'$Account');
          expect(root.cleanName, 'Account');
          expect(root.isSealedRoot, isTrue);
          expect(root.isAbstractIntermediate, isFalse);
          expect(root.isConcreteLeaf, isFalse);
          expect(root.root, isNull);
          expect(root.superTypes, isEmpty);
          expect(root.directSubTypes.map((n) => n.className), [
            r'$NamedAccount',
          ]);

          final mid = root.directSubTypes.single;
          expect(mid.isSealedRoot, isFalse);
          expect(mid.isAbstractIntermediate, isTrue);
          expect(mid.isConcreteLeaf, isFalse);
          expect(mid.root, isNotNull);
          expect(mid.root!.className, r'$Account');
          expect(mid.superTypes.map((n) => n.className), [r'$Account']);

          final leaf = mid.directSubTypes.single;
          expect(leaf.isConcreteLeaf, isTrue);
          expect(leaf.isAbstractIntermediate, isFalse);
          expect(leaf.allConcreteLeaves, isEmpty);
          expect(leaf.superTypes.map((n) => n.className), [
            r'$NamedAccount',
            r'$Account',
          ]);
          // Phase 3b passes each finalized node down as its children's `root`,
          // so a depth-2 node carries its wired parent.
          expect(leaf.root!.className, r'$NamedAccount');
        });
      },
    );

    test(
      'roots collect leaves transitively and resolve superTypes past stubs',
      () async {
        await _withLibrary({'tree.dart': _treeSource}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final root = _root(ir, 'Account');
          expect(root.allConcreteLeaves.map((n) => n.className), [
            r'$UserAccount',
          ]);
          expect(
            root.directSubTypes.single.allConcreteLeaves.map(
              (n) => n.className,
            ),
            [r'$UserAccount'],
          );
          final ancestor = root.directSubTypes.single.superTypes.last;
          expect(ancestor.allConcreteLeaves.map((n) => n.className), [
            r'$UserAccount',
          ]);
        });
      },
    );

    test(
      'nodes are keyed by qualified name so same-named classes coexist',
      () async {
        const dup =
            '''
$_annotationImport
@ZorphyValue(discriminator: 'kind')
class \$Dup {}
''';
        await _withLibraries({'one.dart': dup, 'two.dart': dup}, (
          libraries,
        ) async {
          final ir = HierarchyResolver.resolveLibraries([
            libraries['one.dart']!,
            libraries['two.dart']!,
          ]);
          expect(ir.roots, hasLength(2));
          expect(ir.nodes, hasLength(2));
          final keys = ir.nodes.keys.toList();
          expect(keys.first, isNot(equals(keys.last)));
          for (final key in keys) {
            expect(key, contains('#\$Dup'));
          }
        });
      },
    );

    test(
      'an unannotated intermediate class is skipped in the parent walk',
      () async {
        await _withLibrary({'tree.dart': _treeSource}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final root = _root(ir, 'A');
          expect(root.directSubTypes.map((n) => n.cleanName), ['B']);
          expect(root.allConcreteLeaves.map((n) => n.cleanName), ['B']);
          expect(ir.nodes.keys.where((key) => key.endsWith('#\$M')), isEmpty);
          expect(_descendant(ir, 'B').className, r'$B');
        });
      },
    );
  });

  group('inherited resolution', () {
    test('discriminator, principal key, and replay safety flow down', () async {
      await _withLibrary({'tree.dart': _treeSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final entity = _root(ir, 'E');
        expect(entity.discriminatorKey, 'entityKind');
        expect(entity.principalKey, 'id');
        expect(entity.replaySafe, isNull);
        final entitySub = entity.directSubTypes.single;
        // The wire key belongs to the dispatch: the subtype's own
        // `otherKind` is ignored and the root's key wins.
        expect(entitySub.discriminatorKey, 'entityKind');
        // Entity subtypes inherit the root principal key.
        expect(entitySub.principalKey, 'id');
        expect(entitySub.replaySafe, isNull);
        expect(entitySub.isConcreteLeaf, isTrue);
        expect(entitySub.isSealedRoot, isFalse);
        expect(entitySub.isAbstractIntermediate, isFalse);

        final intent = _root(ir, 'I');
        expect(intent.replaySafe, isTrue);
        expect(intent.principalKey, isNull);
        final intentSub = intent.directSubTypes.single;
        expect(intentSub.replaySafe, isTrue);
        expect(intentSub.discriminatorKey, 'intentKind');
      });
    });

    // zorphy#844: the intent's DECLARED identity name is resolved into the IR
    // — never `runtimeType.toString()` at the call site — and it is scoped to
    // the intent family: it is not the polymorphic dispatch tag, and no other
    // archetype carries one.
    test('the declared intent identity name resolves', () async {
      await _withLibrary({'tree.dart': _treeSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);

        // No `name:` — the generated CLASS name is the default, exactly what
        // `runtimeType.toString()` produced on the identity path before.
        final intent = _root(ir, 'I');
        expect(intent.intentName, 'I');
        // ... and it is NOT the dispatch tag, which stays snake_case.
        expect(intent.discriminatorValue, 'i');
        expect(intent.directSubTypes.single.intentName, 'ISub');

        // A declared name wins over the class name.
        expect(_root(ir, 'RenamedIntent').intentName, 'refreshListings');

        // Not an identity surface: no other archetype resolves an intent name.
        expect(_root(ir, 'E').intentName, isNull);
        expect(_root(ir, 'Shape').intentName, isNull);
      });
    });

    test('a clean graph resolves without diagnostics', () async {
      await _withLibrary({'tree.dart': _treeSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        expect(ir.diagnostics, isEmpty);
        final ok = _root(ir, 'Ok');
        expect(ok.principalKey, 'id');
        expect(ok.discriminatorValue, 'ok');
      });
    });
  });

  group('declared fields', () {
    test(
      'getters and fields are collected in declaration order, statics skipped',
      () async {
        await _withLibrary({'fields.dart': _fieldsSource}, (library) async {
          final node = _root(
            HierarchyResolver.resolveLibrary(library),
            'Order',
          );
          final names = node.fields.map((f) => f.name).toList();
          expect(names, [
            'id',
            'count',
            'note',
            'archived',
            'paid',
            'synced',
            'tier',
            'tierHistory',
            'tierMatrix',
            'tierByOwner',
            'tags',
          ]);
          expect(names, isNot(contains('kind')));
        });
      },
    );

    test('nullability is split from the type text', () async {
      await _withLibrary({'fields.dart': _fieldsSource}, (library) async {
        final node = _root(HierarchyResolver.resolveLibrary(library), 'Order');
        final note = node.fields.firstWhere((f) => f.name == 'note');
        expect(note.type, 'String');
        expect(note.isNullable, isTrue);
        final id = node.fields.firstWhere((f) => f.name == 'id');
        expect(id.type, 'String');
        expect(id.isNullable, isFalse);
      });
    });

    test('domain-bool is read from field and getter annotations', () async {
      await _withLibrary({'fields.dart': _fieldsSource}, (library) async {
        final node = _root(HierarchyResolver.resolveLibrary(library), 'Order');
        expect(
          node.fields.firstWhere((f) => f.name == 'archived').isDomainBool,
          isTrue,
        );
        expect(
          node.fields.firstWhere((f) => f.name == 'synced').isDomainBool,
          isTrue,
        );
        expect(
          node.fields.firstWhere((f) => f.name == 'paid').isDomainBool,
          isFalse,
        );
      });
    });

    test(
      'enum fields carry values; collection element enums are named',
      () async {
        await _withLibrary({'fields.dart': _fieldsSource}, (library) async {
          final node = _root(
            HierarchyResolver.resolveLibrary(library),
            'Order',
          );
          final tier = node.fields.firstWhere((f) => f.name == 'tier');
          expect(tier.isEnum, isTrue);
          expect(tier.enumValues, ['basic', 'pro', 'enterprise']);
          expect(tier.type, 'AccountTier');
          expect(tier.enumElementTypes, isEmpty);

          final history = node.fields.firstWhere(
            (f) => f.name == 'tierHistory',
          );
          expect(history.isEnum, isFalse);
          expect(history.enumElementTypes, contains('AccountTier'));

          final matrix = node.fields.firstWhere((f) => f.name == 'tierMatrix');
          expect(matrix.enumElementTypes, contains('AccountTier'));

          final byOwner = node.fields.firstWhere(
            (f) => f.name == 'tierByOwner',
          );
          expect(byOwner.enumElementTypes, contains('AccountTier'));

          final tags = node.fields.firstWhere((f) => f.name == 'tags');
          expect(tags.isEnum, isFalse);
          expect(tags.enumElementTypes, isEmpty);
        });
      },
    );

    test('constructor defaults are read per field name', () async {
      await _withLibrary({'fields.dart': _fieldsSource}, (library) async {
        final node = _root(HierarchyResolver.resolveLibrary(library), 'Order');
        expect(
          node.fields.firstWhere((f) => f.name == 'count').constructorDefault,
          '0',
        );
        expect(
          node.fields.firstWhere((f) => f.name == 'note').constructorDefault,
          "'none'",
        );
        expect(
          node.fields.firstWhere((f) => f.name == 'id').constructorDefault,
          isNull,
        );
        expect(
          node.fields.firstWhere((f) => f.name == 'paid').constructorDefault,
          isNull,
        );
      });
    });

    test('the first constructor declaring a default wins', () async {
      await _withLibrary({'fields.dart': _fieldsSource}, (library) async {
        final node = _root(HierarchyResolver.resolveLibrary(library), 'Two');
        final code = node.fields.firstWhere((f) => f.name == 'code');
        expect(code.constructorDefault, "'first'");
      });
    });

    test('type parameters are captured as text', () async {
      await _withLibrary({'fields.dart': _fieldsSource}, (library) async {
        final node = _root(HierarchyResolver.resolveLibrary(library), 'Box');
        expect(node.typeParameters, ['T extends Object']);
      });
    });
  });

  // The mutation sweep's test target is `test/runtime` (zorphy#1100): the
  // finite/non-finite split in `_lowerConstant` must be asserted HERE, or the
  // sweep's mutants of that branch survive even though the mirrored pair
  // `test/parser/hierarchy_resolver/resolve_phases_test.dart` covers them.
  group('@ZorphyMock example lowering (zorphy#1100)', () {
    const source =
        '''
$_annotationImport
@ZorphyEntity(principalKey: #id)
abstract class \$Ratio {
  String get id;
  @ZorphyMock(example: 1.5)
  double get ratio;
  @ZorphyMock(example: double.infinity)
  double get upper;
}
''';

    test('a finite double example lowers to its literal', () async {
      await _withLibrary({'ratio.dart': source}, (library) async {
        final node = _root(HierarchyResolver.resolveLibrary(library), 'Ratio');
        final ratio = node.fields.firstWhere((f) => f.name == 'ratio');
        expect(ratio.mockHint?.example, 1.5);
      });
    });

    test('a non-finite double example is dropped', () async {
      await _withLibrary({'ratio.dart': source}, (library) async {
        final node = _root(HierarchyResolver.resolveLibrary(library), 'Ratio');
        final upper = node.fields.firstWhere((f) => f.name == 'upper');
        expect(upper.mockHint, isNull);
      });
    });
  });

  group('diagnostics', () {
    test('E002 reports a mixed-archetype subtype once per node', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final stateDiag = _diags(
          ir,
          ZorphyDiagnosticCode.e002MixedArchetypes,
        ).singleWhere((d) => d.nodeName == r'$S');
        expect(
          stateDiag.message,
          r'S is a @ZorphyState but implements R, a @ZorphyEntity',
        );
        final intentDiag = _diags(
          ir,
          ZorphyDiagnosticCode.e002MixedArchetypes,
        ).singleWhere((d) => d.nodeName == r'$I2');
        expect(
          intentDiag.message,
          r'I2 is a @ZorphyIntent but implements R, a @ZorphyEntity',
        );
      });
    });

    test('E002 stops at the nearest mismatching ancestor', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final forX = _diags(
          ir,
          ZorphyDiagnosticCode.e002MixedArchetypes,
        ).where((d) => d.nodeName == r'$X');
        expect(forX, hasLength(1));
        expect(
          forX.first.message,
          r'X is a @ZorphyState but implements Y, a @ZorphyIntent',
        );
      });
    });

    test('E002 labels every archetype family', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final yDiag = _diags(
          ir,
          ZorphyDiagnosticCode.e002MixedArchetypes,
        ).singleWhere((d) => d.nodeName == r'$Y');
        expect(
          yDiag.message,
          r'Y is a @ZorphyIntent but implements R, a @ZorphyEntity',
        );
      });
    });

    test('E001 fires when an entity root has no principal key', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final diag = _diags(
          HierarchyResolver.resolveLibrary(library),
          ZorphyDiagnosticCode.e001MissingPrincipalKey,
        ).singleWhere((d) => d.nodeName == r'$NoKey');
        expect(
          diag.message,
          r'NoKey is an @ZorphyEntity root with no principalKey; '
          'declare one (e.g. principalKey: #id, or a composite '
          'principalKey: [#sellerId, #sku])',
        );
      });
    });

    test('E001 fires when the principal key names no field', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final diag = _diags(
          HierarchyResolver.resolveLibrary(library),
          ZorphyDiagnosticCode.e001MissingPrincipalKey,
        ).singleWhere((d) => d.nodeName == r'$BadKey');
        expect(
          diag.message,
          r'BadKey principalKey "missing" names no field on the class',
        );
      });
    });

    test('E001 fires when a principal key component repeats', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final diag = _diags(
          HierarchyResolver.resolveLibrary(library),
          ZorphyDiagnosticCode.e001MissingPrincipalKey,
        ).singleWhere((d) => d.nodeName == r'$DupKey');
        expect(
          diag.message,
          r'DupKey principalKey lists "id" more than once; declare each '
          'component once (e.g. principalKey: [#sellerId, #sku])',
        );
      });
    });

    test('E001 fires when the principal key is nullable', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final diag = _diags(
          HierarchyResolver.resolveLibrary(library),
          ZorphyDiagnosticCode.e001MissingPrincipalKey,
        ).singleWhere((d) => d.nodeName == r'$NullKey');
        expect(
          diag.message,
          'NullKey principalKey "id" is nullable; '
          'a principal key must be non-nullable',
        );
      });
    });

    test(
      'E001 fires when the principal key is neither String nor int',
      () async {
        await _withLibrary({'mix.dart': _mixSource}, (library) async {
          final diag = _diags(
            HierarchyResolver.resolveLibrary(library),
            ZorphyDiagnosticCode.e001MissingPrincipalKey,
          ).singleWhere((d) => d.nodeName == r'$BoolKey');
          expect(
            diag.message,
            'BoolKey principalKey "id" must be a String or an int, not bool',
          );
        });
      },
    );

    test(
      r'E001 reports coordinates for an archetype without the $ prefix',
      () async {
        await _withLibrary({'mix.dart': _mixSource}, (library) async {
          final diag =
              _diags(
                HierarchyResolver.resolveLibrary(library),
                ZorphyDiagnosticCode.e001MissingPrincipalKey,
              ).firstWhere(
                (d) =>
                    d.nodeName == 'Unprefixed' &&
                    d.message.contains('Invalid archetype declaration'),
              );
          expect(diag.line, isNotNull);
          expect(diag.column, isNotNull);
          expect(diag.message, contains('mix.dart'));
          expect(diag.render(), contains(' (${diag.line}:${diag.column})'));
        });
      },
    );

    test(
      'E003 fires on discriminator-value collisions inside one hierarchy',
      () async {
        await _withLibrary({'mix.dart': _mixSource}, (library) async {
          final dup = _diags(
            HierarchyResolver.resolveLibrary(library),
            ZorphyDiagnosticCode.e003DuplicateDiscriminator,
          );
          expect(dup, hasLength(1));
          expect(dup.first.nodeName, r'$Ui_Node');
          expect(
            dup.first.message,
            'discriminatorValue "ui_node" is already used by \$UiNode '
            'in the RootD hierarchy',
          );
        });
      },
    );

    test(
      'E006 fires on empty and duplicate intent names inside one hierarchy',
      () async {
        await _withLibrary({'mix.dart': _mixSource}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final e006 = _diags(ir, ZorphyDiagnosticCode.e006DuplicateIntentName);
          expect(e006, hasLength(2));
          final empty = e006.singleWhere(
            (d) => d.nodeName == r'$EmptyNamedIntent',
          );
          expect(
            empty.message,
            'intent name "" is empty; set @ZorphyIntent(name: …)',
          );
          final duplicate = e006.singleWhere(
            (d) => d.nodeName == r'$SharedLeafIntent',
          );
          expect(
            duplicate.message,
            r'intent name "shared" is already used by $SharedRootIntent '
            r'in the SharedRootIntent hierarchy',
          );
        });
      },
    );

    test('E004 rejects non-canonical intent field types', () async {
      await _withLibrary({'intent.dart': _intentSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final e004 = _diags(ir, ZorphyDiagnosticCode.e004FieldNotEncodable);
        expect(e004.map((d) => d.nodeName).toSet(), {
          r'$Base',
          r'$Leaf',
          r'$Unsafe',
        });
        final leafDiags = e004.where((d) => d.nodeName == r'$Leaf');
        // `stamp` is a `DateTime` — on the #600 allowlist, so no longer flagged;
        // only the unknown `WeirdRef` payload is rejected, with the new fix line.
        expect(leafDiags.map((d) => d.message).toList(), <String>[
          'intent field "payload" has type "WeirdRef" with no canonical '
              'command wire envelope.\n  --> fix: replace `WeirdRef` with a '
              '`@ZorphyValue` command payload.',
        ]);
      });
    });

    test(
      'E005 fires when an intent field collides with the discriminator key',
      () async {
        await _withLibrary({'intent.dart': _intentSource}, (library) async {
          final diag = _diags(
            HierarchyResolver.resolveLibrary(library),
            ZorphyDiagnosticCode.e005DiscriminatorCollision,
          ).singleWhere((d) => d.nodeName == r'$Tagged');
          expect(
            diag.message,
            'intent field "kind" collides with the discriminator key "kind"; '
            'the wire tag would be lost — rename the field or set a different '
            'discriminator on @ZorphyIntent',
          );
        });
      },
    );

    test('canonical intent types produce no payload diagnostics', () async {
      await _withLibrary({'intent.dart': _intentSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        expect(
          _diags(
            ir,
            ZorphyDiagnosticCode.e004FieldNotEncodable,
          ).where((d) => d.nodeName == r'$Safe'),
          isEmpty,
        );
        expect(
          _diags(
            ir,
            ZorphyDiagnosticCode.e005DiscriminatorCollision,
          ).where((d) => d.nodeName == r'$Safe'),
          isEmpty,
        );
      });
    });

    test('unconstrained intent field types are rejected', () async {
      await _withLibrary({'intent.dart': _intentSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final messages = _diags(ir, ZorphyDiagnosticCode.e004FieldNotEncodable)
            .where((d) => d.nodeName == r'$Unsafe')
            .map((d) => d.message)
            .join('\n');
        for (final field in <String>['o', 'onull', 'dyn', 'raw', 'l']) {
          expect(
            messages,
            contains('intent field "$field"'),
            reason: '$field has no canonical JSON form',
          );
        }
      });
    });

    test('#600 accepts ZorphyPatch/@ZorphyValue/scalar command payloads', () async {
      await _withLibrary({'command.dart': _commandIntentSource}, (
        library,
      ) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        expect(
          _diags(
            ir,
            ZorphyDiagnosticCode.e004FieldNotEncodable,
          ).where((d) => d.nodeName == r'$AddProduct'),
          isEmpty,
          reason:
              'patch/value/DateTime/Duration/Uri/enum/List<value> are allowed',
        );
      });
    });

    test(
      '#606 review fail-closes the shapes with no boundary wire codec',
      () async {
        await _withLibrary({'rejected.dart': _rejectedCommandSource}, (
          library,
        ) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final rejected = _diags(
            ir,
            ZorphyDiagnosticCode.e004FieldNotEncodable,
          ).map((d) => d.nodeName).toSet();
          expect(
            rejected,
            containsAll(<String>[
              r'$RejectDynamic',
              r'$RejectIterable',
              r'$RejectSet',
              r'$RejectNestedList',
              r'$RejectLeafPatch',
              r'$RejectLocalValueSet',
            ]),
            reason:
                'dynamic/Iterable/Set/nested collection/hierarchy-leaf '
                'patch/local value with a non-canonical field have no '
                'boundary wire codec and must fail closed',
          );
          final localValueDiag = _diags(
            ir,
            ZorphyDiagnosticCode.e004FieldNotEncodable,
          ).singleWhere((d) => d.nodeName == r'$RejectLocalValueSet');
          expect(
            localValueDiag.message,
            contains('LocalValueWithSet'),
            reason:
                'a local @ZorphyValue carrying a Set field has no '
                'canonical wire form (issue #606 review)',
          );
        });
      },
    );

    test(
      '#606 review rejects an imported @ZorphyValue without codec metadata',
      () async {
        await _withLibraries(
          {
            'values.dart': _importedValueSource,
            'intents.dart': _importingIntentSource,
          },
          (libraries) async {
            final ir = HierarchyResolver.resolveLibrary(
              libraries['intents.dart']!,
            );
            final e004 = _diags(
              ir,
              ZorphyDiagnosticCode.e004FieldNotEncodable,
            ).singleWhere((d) => d.nodeName == r'$UsesImported');
            expect(
              e004.message,
              contains('ImportedData'),
              reason: 'an imported value has no codec metadata in knownNodes',
            );
          },
        );
      },
    );

    test('#600 raw @ZorphyEntity intent field fails closed with the fix line', () async {
      await _withLibrary({'command.dart': _commandIntentSource}, (
        library,
      ) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final e004 = _diags(
          ir,
          ZorphyDiagnosticCode.e004FieldNotEncodable,
        ).singleWhere((d) => d.nodeName == r'$BadProduct');
        expect(
          e004.message,
          'intent field "product" has entity type "Product" with no canonical '
          'command wire envelope.\n  --> fix: replace `Product` with '
          '`ZorphyPatch<Product>` for partial aggregate mutations, or a '
          '`@ZorphyValue` command payload.',
        );
      });
    });

    test('#606 review keeps the collection shape in the E004 fix line', () async {
      await _withLibrary({'rejected.dart': _rejectedCommandSource}, (
        library,
      ) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        String messageFor(String node) => _diags(
          ir,
          ZorphyDiagnosticCode.e004FieldNotEncodable,
        ).singleWhere((d) => d.nodeName == node).message;

        // A collection keeps its STRUCTURE in the suggestion: the element is
        // wrapped in `ZorphyPatch<…>`, never the whole declared type. A `Set`
        // is a non-`Map` collection, so it takes the element-wrapping branch.
        expect(
          messageFor(r'$RejectSet'),
          'intent field "tags" has type "Set<String>" with no canonical '
          'command wire envelope.\n'
          '  --> fix: replace `Set<String>` with `Set<ZorphyPatch<String>>` '
          'so the entity element becomes a patch, or a `@ZorphyValue` command '
          'payload.',
        );

        // A `Map<K, V>` wraps the VALUE and leaves the String key alone —
        // the key/value split is the `lastIndexOf(',')` +1 that this pins.
        expect(
          messageFor(r'$RejectMap'),
          'intent field "ttl" has type "Map<String, Set<String>>" with no '
          'canonical command wire envelope.\n'
          '  --> fix: replace `Map<String, Set<String>>` with '
          '`Map<String, ZorphyPatch<Set<String>>>` so the entity element '
          'becomes a patch, or a `@ZorphyValue` command payload.',
        );
      });
    });
  });

  group('unions', () {
    test(
      'redirecting factories lower to synthetic leaves of the union root',
      () async {
        await _withLibrary({'union.dart': _unionSource}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final root = _root(ir, 'AppFailure');
          expect(root.isUnion, isTrue);
          expect(root.isSealedRoot, isTrue);
          expect(root.discriminatorKey, 'failureKind');
          final variantNames = root.directSubTypes.map((n) => n.cleanName);
          expect(
            variantNames,
            containsAll(['NetworkFailure', 'TimeoutFailure']),
          );
          expect(variantNames, isNot(contains('Stray')));

          final network = root.directSubTypes.firstWhere(
            (n) => n.cleanName == 'NetworkFailure',
          );
          expect(network.isSyntheticLeaf, isTrue);
          expect(network.archetype, ArchetypeKind.value);
          expect(
            network.isUnion,
            isTrue,
            reason: 'a variant belongs to the union hierarchy',
          );
          expect(
            network.discriminatorKey,
            'failureKind',
            reason: 'the variant inherits the union root discriminator',
          );
        });
      },
    );

    test('variant factories and user members land on the root only', () async {
      await _withLibrary({'union.dart': _unionSource}, (library) async {
        final root = _root(
          HierarchyResolver.resolveLibrary(library),
          'AppFailure',
        );
        expect(root.variantFactories.map((f) => f.name), [
          'network',
          'timeout',
          'stray',
        ]);
        expect(
          root.variantFactories.first.variantClassName,
          r'$NetworkFailure',
        );
        expect(
          root.userMembers.map((m) => m.name),
          containsAll(['custom', 'tally']),
        );
        final network = root.directSubTypes.firstWhere(
          (n) => n.cleanName == 'NetworkFailure',
        );
        expect(network.variantFactories, isEmpty);
        expect(network.userMembers, isEmpty);
      });
    });

    test(
      'variants without a fromTrusted constructor are reported on the root',
      () async {
        await _withLibrary({'union.dart': _unionSource}, (library) async {
          final root = _root(
            HierarchyResolver.resolveLibrary(library),
            'AppFailure',
          );
          final timeout = root.directSubTypes.firstWhere(
            (n) => n.cleanName == 'TimeoutFailure',
          );
          final network = root.directSubTypes.firstWhere(
            (n) => n.cleanName == 'NetworkFailure',
          );
          expect(
            root.variantsWithoutFromTrusted,
            contains(timeout.qualifiedName),
          );
          expect(
            root.variantsWithoutFromTrusted,
            isNot(contains(network.qualifiedName)),
          );
          expect(
            root.variantsWithoutFromTrusted.any(
              (identity) => identity.endsWith(r'$Stray'),
            ),
            isFalse,
          );
        });
      },
    );

    test(
      'a variant implementing its own union root is not a conflict',
      () async {
        await _withLibrary({'union.dart': _unionSource}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final root = _root(ir, 'OU');
          expect(root.directSubTypes.map((n) => n.cleanName), ['OV']);
          expect(
            _diags(
              ir,
              ZorphyDiagnosticCode.e002MixedArchetypes,
            ).where((d) => d.message.contains('OV')),
            isEmpty,
          );
        });
      },
    );

    test('a variant implementing a DIFFERENT root keeps that parent and is '
        'reported as a dropped union edge', () async {
      await _withLibrary({'union.dart': _unionSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final dropped = _diags(
          ir,
          ZorphyDiagnosticCode.e002MixedArchetypes,
        ).where((d) => d.message.contains('would be silently dropped'));
        expect(dropped, hasLength(1));
        expect(
          dropped.first.message,
          'Stray has multiple archetype supertypes (OtherRoot, AppFailure); '
          'only OtherRoot is used and AppFailure would be silently dropped '
          '(mixed/diamond archetypes)',
        );
        expect(dropped.first.nodeName, 'Stray');
        final other = _root(ir, 'OtherRoot');
        expect(other.directSubTypes.map((n) => n.cleanName), ['Stray']);
        expect(_descendant(ir, 'Stray').isSyntheticLeaf, isTrue);
      });
    });

    test('a non-union class ignores factory targets', () async {
      await _withLibrary({'union.dart': _unionSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        expect(ir.roots.map((n) => n.cleanName), isNot(contains('PlainU')));
        expect(
          ir.nodes.keys.where((key) => key.endsWith('#\$OneImpl')),
          isEmpty,
        );
      });
    });
  });

  group('indexes (issue #996)', () {
    test(
      'each index shape reports its own E007 and a valid one is silent',
      () async {
        await _withLibrary({'indexes.dart': _indexSource}, (library) async {
          final ir = HierarchyResolver.resolveLibrary(library);
          final e007 = _diags(ir, ZorphyDiagnosticCode.e007InvalidIndex);
          String messagesOf(String node) => e007
              .where((diagnostic) => diagnostic.nodeName == node)
              .map((diagnostic) => diagnostic.message)
              .join('\n');

          // A valid index on a root names a declared field exactly once.
          expect(messagesOf(r'$CleanRoot'), isEmpty);
          // An undeclared component.
          expect(
            messagesOf(r'$UnknownFieldRoot'),
            contains('is not a declared instance field'),
          );
          // A repeated component.
          expect(messagesOf(r'$DuplicateRoot'), contains('more than once'));
          // An index with no components.
          expect(
            messagesOf(r'$EmptyIndexRoot'),
            contains('declares no components'),
          );
          // A non-symbol component.
          expect(
            messagesOf(r'$MalformedRoot'),
            contains('lists a malformed component'),
          );
          // An index below the entity root.
          expect(messagesOf(r'$IndexChild'), contains('subtype'));
        });
      },
    );
  });

  group('generic interfaces on intents (ZORPHY_E011 member-drop)', () {
    test('an interface naming the own parameter with members is dropped; a '
        'marker is kept', () async {
      await _withLibrary({'interfaces.dart': _interfaceSource}, (
        library,
      ) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final drops = _diags(
          ir,
          ZorphyDiagnosticCode.e011InterfaceTypeParameter,
        );
        String messagesOf(String node) => drops
            .where((diagnostic) => diagnostic.nodeName == node)
            .map((diagnostic) => diagnostic.message)
            .join('\n');

        // The generated intent cannot prove it conforms to a member-declaring
        // interface that names its own type parameter (#1453 E011 drop).
        expect(messagesOf(r'$HolderIntent'), contains('Holder<T>'));
        // The same T is found through a nested type argument.
        expect(messagesOf(r'$NestedIntent'), contains('Holder<List<T>>'));
        // A marker interface has no members: nothing is proven unsafe.
        expect(messagesOf(r'$MarkerIntent'), isEmpty);
      });
    });
  });

  group('the archetype member reference pattern', () {
    test('its text is pinned beside its behaviour', () {
      expect(
        archetypeMemberReference.pattern,
        r'\$[A-Za-z_]\w*(\s*<[^;]*?>)?\s*[.(]',
      );
      expect(archetypeMemberReference.hasMatch(r'$Child(1)'), isTrue);
      expect(archetypeMemberReference.hasMatch(r'const <$Child>[]'), isFalse);
    });
  });

  group('implements clause text', () {
    test('a prefixed interface keeps the spelling that resolves', () async {
      await _withLibraries(
        {
          'contract.dart': _contractSource,
          'intent.dart': _prefixedIntentSource,
        },
        (libraries) async {
          final ir = HierarchyResolver.resolveLibrary(
            libraries['intent.dart']!,
          );
          final node = _root(ir, 'PrefixedIntent');
          expect(node.declaredInterfaces, ['k.Contract']);
        },
      );
    });
  });

  group('wire naming', () {
    test('discriminator values use the shared snake-case naming', () async {
      await _withLibrary({'mix.dart': _mixSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final values = ir.nodes.values
            .map((n) => '${n.cleanName}:${n.discriminatorValue}')
            .toSet();
        expect(values, contains('ZfaButtonNode:zfa_button_node'));
        expect(values, contains('Ui_Node:ui_node'));
        expect(values, contains('UiNode:ui_node'));
      });
    });

    test('snakeCaseName delegates to the shared naming util', () {
      expect(snakeCaseName(r'$ZfaButtonNode'), 'zfa_button_node');
      expect(snakeCaseName('Ui_Node'), 'ui_node');
      expect(snakeCaseName(''), '');
    });

    test('resolves @ZorphyField(wireName:, ignore:) and @JsonKey(name:) '
        'on getters and concrete fields (#1025)', () async {
      const wireMetaSource =
          '''
import 'package:json_annotation/json_annotation.dart';
$_annotationImport
@ZorphyValue()
abstract class \$WireGetterRecord {
  @ZorphyField(wireName: 'ext_id')
  String get id;

  @ZorphyField(wireName: '')
  String get emptyWire;

  @ZorphyField(ignore: true)
  String get localOnly;

  @JsonKey(name: 'display_name')
  String get displayName;

  @JsonKey(name: '')
  String get emptyJsonKey;

  @ZorphyField(wireName: 'zorphy_wins')
  @JsonKey(name: 'json_loses')
  String get precedence;
}

@ZorphyValue()
class \$WireFieldRecord {
  @ZorphyField(wireName: 'field_key')
  final String token = '';

  @ZorphyField(ignore: true)
  final String scratch = '';

  @JsonKey(name: 'field_json')
  final String label = '';

  const \$WireFieldRecord();
}
''';
      await _withLibrary({'wire_meta.dart': wireMetaSource}, (library) async {
        final ir = HierarchyResolver.resolveLibrary(library);
        final getterNode = _root(ir, 'WireGetterRecord');
        expect(
          {
            for (final f in getterNode.fields)
              f.name: (f.wireName, f.isIgnored),
          },
          {
            'id': ('ext_id', false),
            'emptyWire': (null, false),
            'localOnly': (null, true),
            'displayName': ('display_name', false),
            'emptyJsonKey': (null, false),
            'precedence': ('zorphy_wins', false),
          },
        );
        final fieldNode = _root(ir, 'WireFieldRecord');
        expect(
          {for (final f in fieldNode.fields) f.name: (f.wireName, f.isIgnored)},
          {
            'token': ('field_key', false),
            'scratch': (null, true),
            'label': ('field_json', false),
          },
        );
      });
    });
  });
}
