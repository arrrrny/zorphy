// Regression tests for issue #1169: named constructors declared on a
// @ZorphyValue spec are mirrored onto the generated concrete class.
//
// The defect: only the primary const constructor (and `fromTrusted`) reached
// the `.zorphy.dart` part, so `$Config.mockFirst(...)` was silently dropped
// and `Config.mockFirst()` failed with `Undefined name`.
//
// The contract these tests pin:
//  * a NAMED constructor of a value spec is mirrored with its parameter list
//    (names, requiredness, defaults), its initializer list (asserts and
//    transforms included) and its documentation;
//  * a redirecting factory is mirrored when its target is a constructor the
//    generated class actually has;
//  * a constructor the mirror cannot reproduce exactly (an uninitialized
//    field, an unportable default, a body, a name the generated class already
//    declares) is skipped, never emitted half-right;
//  * the mirror is value-archetype only.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import '../support/probe_analysis_options.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [sources] and composes its v3 fragment, returning the IR and the
/// emitted source.
Future<(PolymorphicIr, String)> _compose(Map<String, String> sources) async {
  final root = Directory('test/.issue1169_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final composed = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return (ir, composed);
}

String _tight(String out) => out
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(',)', ')')
    .replaceAll(',]', ']')
    .replaceAll(',}', '}');

/// Creates a probe package depending on this checkout's annotations, writes
/// [files] under `lib/`, and returns the fixture path.
Directory _probe(Map<String, String> files) {
  final probe = Directory('test/.issue1169_analyze').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_1169\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: '
    '${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}'
    '\n',
  );
  writeProbeAnalysisOptions(fixture.path);
  Directory('${fixture.path}/lib').createSync();
  for (final entry in files.entries) {
    File('${fixture.path}/lib/${entry.key}').writeAsStringSync(entry.value);
  }
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: fixture.path);
  expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  return fixture;
}

/// The issue's own example shape: a value whose spec declares an unnamed
/// const constructor and two named const constructors, one of them carrying
/// an initializer list.
const _configShape =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

class ZfaMarketContext {
  const ZfaMarketContext();
}

const zfaDefaultMarket = ZfaMarketContext();

@ZorphyValue()
abstract class $ZuraffaCommerceConfig {
  final ZfaMarketContext initialMarket;
  final Uri? vendureEndpoint;

  const $ZuraffaCommerceConfig({
    this.initialMarket = zfaDefaultMarket,
    this.vendureEndpoint,
  });

  /// A market-only config, with no vendure endpoint.
  const $ZuraffaCommerceConfig.mockFirst({
    this.initialMarket = zfaDefaultMarket,
  }) : vendureEndpoint = null;

  const $ZuraffaCommerceConfig.liveVendure({
    required this.vendureEndpoint,
    this.initialMarket = zfaDefaultMarket,
  });
}
''';

void main() {
  group('#1169 a value spec named constructor is mirrored', () {
    test('a named const constructor with an initializer list is mirrored '
        'parameter for parameter', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      expect(
        _tight(out),
        contains(
          'constZuraffaCommerceConfig.mockFirst('
          '{this.initialMarket=zfaDefaultMarket}):vendureEndpoint=null;',
        ),
        reason:
            r'the spec `const $ZuraffaCommerceConfig.mockFirst({this.'
            'initialMarket = zfaDefaultMarket}) : vendureEndpoint = null` '
            'is mirrored with its field formal, its default AND its '
            'initializer list',
      );
    });

    test('a second named constructor is mirrored beside the first', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      expect(
        _tight(out),
        contains(
          'constZuraffaCommerceConfig.liveVendure('
          '{requiredthis.vendureEndpoint,'
          'this.initialMarket=zfaDefaultMarket});',
        ),
      );
    });

    test('the declaration documentation is preserved', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      expect(
        out,
        contains('/// A market-only config, with no vendure endpoint.'),
      );
    });

    test(
      'positional parameters mirror as positional, optional included',
      () async {
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Measure {
  final int amount;
  final String unit;

  const $Measure({required this.amount, this.unit = 'px'});

  const $Measure.metric(this.amount, [this.unit = 'cm']);
}
''',
        });
        expect(
          _tight(out),
          contains("constMeasure.metric(this.amount,[this.unit='cm']);"),
        );
      },
    );

    test('a plain parameter and its initializer transform are mirrored '
        'together', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Clamped {
  final int seats;

  const $Clamped.named({required int seats}) : seats = seats < 0 ? 0 : seats;
}
''',
      });
      expect(
        _tight(out),
        contains(
          'constClamped.named({requiredintseats}):seats=seats<0?0:seats;',
        ),
        reason:
            'the parameter is a plain one (no `this.`), and the transform it '
            'feeds is mirrored with it',
      );
    });

    test('an assert initializer travels with the constructor', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Money {
  final int cents;

  const $Money({required this.cents});

  const $Money.positive(this.cents) : assert(cents > 0);
}
''',
      });
      expect(
        _tight(out),
        contains('constMoney.positive(this.cents):assert(cents>0);'),
        reason:
            'unlike the #823 unnamed mirror, the named mirror carries the '
            'whole initializer list, so the invariant travels',
      );
    });

    test('a default naming an archetype in TYPE position is lowered', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
sealed class $Child {
  const $Child();
}

@ZorphyValue()
final class $Parent {
  final List<$Child> children;

  const $Parent.named({this.children = const <$Child>[]});
}
''',
      });
      expect(
        _tight(out),
        contains('constParent.named({this.children=const<Child>[]});'),
        reason:
            r'the spliced default gets the same token-aware `$`-lowering the '
            'unnamed mirror (#823) applies: the generated class is `Child`',
      );
    });

    test('a redirecting factory to the mirrored unnamed constructor', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Count {
  final int cents;

  const $Count({required this.cents});

  const factory $Count.zero({required int cents}) = $Count;
}
''',
      });
      expect(
        _tight(out),
        contains('constfactoryCount.zero({requiredintcents})=Count;'),
        reason: 'the target is the mirrored const unnamed constructor',
      );
    });

    test(
      'a redirecting factory to another mirrored named constructor',
      () async {
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Shirt {
  final String size;

  const $Shirt({required this.size});

  const $Shirt.small() : size = 'S';

  const factory $Shirt.tiny() = $Shirt.small;
}
''',
        });
        final tight = _tight(out);
        expect(tight, contains("constShirt.small():size='S';"));
        expect(tight, contains('constfactoryShirt.tiny()=Shirt.small;'));
      },
    );

    test('a typed field formal keeps its declared type', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Narrow {
  final num n;

  const $Narrow({required this.n});

  const $Narrow.onlyInt(int this.n);
}
''',
      });
      expect(
        _tight(out),
        contains('constNarrow.onlyInt(intthis.n);'),
        reason:
            'Dart allows a field formal to carry a type narrower than the '
            'field: dropping it widens the generated parameter to `num`',
      );
    });

    test('a redirect chain declared before its target is resolved', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Chain {
  final int value;

  const $Chain({required this.value});

  const factory $Chain.first(int value) = $Chain.second;

  const factory $Chain.second(int value) = $Chain.third;

  const $Chain.third(int value) : value = value;
}
''',
      });
      final tight = _tight(out);
      expect(tight, contains('constChain.third(intvalue):value=value;'));
      expect(
        tight,
        contains('constfactoryChain.second(intvalue)=Chain.third;'),
      );
      expect(
        tight,
        contains('constfactoryChain.first(intvalue)=Chain.second;'),
        reason: 'the fixpoint must resolve a target declared after the alias',
      );
    });

    test('a redirect whose generated target accepts it is mirrored', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Scalar {
  final int value;

  const $Scalar({required this.value});

  const $Scalar.fromTrusted(this.value);

  const factory $Scalar.alias({required int value}) = $Scalar.fromTrusted;
}
''',
      });
      expect(
        _tight(out),
        contains(
          'constfactoryScalar.alias({requiredintvalue})=Scalar.fromTrusted;',
        ),
        reason: 'a scalar fromTrusted is const and takes the same named list',
      );
    });
    test('a collection field formal documents the aliasing', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Holder {
  final List<int> items;

  const $Holder({required this.items});

  const $Holder.copy(this.items);
}
''',
      });
      expect(
        out,
        contains('does not copy them'),
        reason:
            'a field formal stores the caller collection as-is; the generated '
            'docs must name fromTrusted as the snapshotting entry point',
      );
    });
  });

  group('#1169 a redirect the generated target cannot accept is skipped', () {
    test('a positional alias to the named fromTrusted seam', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Box {
  final int value;

  const $Box({required this.value});

  const $Box.fromTrusted(this.value);

  const factory $Box.alias(int value) = $Box.fromTrusted;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Box.alias(')),
        reason:
            'the generated fromTrusted takes `{required this.value}`; a '
            'positional alias cannot redirect to it',
      );
    });

    test('a const alias to the snapshotting fromTrusted seam', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Bag {
  final List<int> items;

  const $Bag({required this.items});

  const $Bag.fromTrusted(this.items);

  const factory $Bag.alias({required List<int> items}) = $Bag.fromTrusted;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Bag.alias(')),
        reason:
            'a collection field makes the generated fromTrusted snapshot (and '
            'therefore non-const), so a const alias cannot redirect to it',
      );
    });

    test('a no-arg alias to a spec fromTrusted with parameters', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Bag2 {
  final List<int> items;

  const $Bag2({required this.items});

  const $Bag2.fromTrusted([List<int> items = const []]) : items = items;

  const factory $Bag2.one() = $Bag2.fromTrusted;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Bag2.one(')),
        reason:
            'the spec fromTrusted is optional-positional, the generated seam '
            'is `{required items}`: the alias supplies nothing for it',
      );
    });
  });

  group('#1169 a named constructor the mirror cannot reproduce is skipped', () {
    test('one that leaves a field uninitialized', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Partial {
  final String id;
  String get label;

  const $Partial.named({required this.id});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Partial.named(')),
        reason:
            '`label` would be an uninitialized final on the generated class',
      );
    });

    test('one whose default names an own static member', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Example {
  static const fallback = 'x';

  final String id;
  final String label;

  const $Example({required this.id, this.label = ''});

  const $Example.named({required this.id, this.label = fallback});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Example.named(')),
        reason: 'the generated class does not re-declare `fallback`',
      );
    });

    test('one whose compound default names an own static member', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Compound {
  static const fallback = 1;

  final List<int> items;

  const $Compound({required this.items});

  const $Compound.named({List<int> seed = const [fallback]}) : items = seed;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Compound.named(')),
        reason:
            'the own static is nested in a collection literal; a whole-string '
            'check would miss it while the generated class cannot resolve it',
      );
    });

    test('one whose compound default names a library constant', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

const libraryFallback = 1;

@ZorphyValue()
final class $CompoundOk {
  final List<int> items;

  const $CompoundOk({required this.items});

  const $CompoundOk.named({List<int> seed = const [libraryFallback]})
      : items = seed;
}
''',
      });
      expect(
        _tight(out),
        contains(
          'constCompoundOk.named({List<int>seed=const[libraryFallback]})'
          ':items=seed;',
        ),
        reason: 'a library-level constant resolves in the shared part',
      );
    });

    test('one whose initializer names an own static member', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Seed {
  static const fallback = 'x';

  final String label;

  const $Seed({required this.label});

  const $Seed.named() : label = fallback;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Seed.named(')),
        reason:
            'the parsed AST is unresolved, so ownership must be decided by '
            'name: `fallback` is a spec static the generated class lacks',
      );
    });

    test('one whose initializer names a library constant', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

const libraryLabel = 'x';

@ZorphyValue()
final class $SeedOk {
  final String label;

  const $SeedOk({required this.label});

  const $SeedOk.named() : label = libraryLabel;
}
''',
      });
      expect(
        _tight(out),
        contains('constSeedOk.named():label=libraryLabel;'),
        reason: 'a library-level constant is visible in the shared part',
      );
    });

    test('one whose initializer constructs another archetype', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Child {
  final int cents;

  const $Child(this.cents);
}

@ZorphyValue()
final class $Parent {
  final $Child child;

  const $Parent({required this.child});

  const $Parent.named() : child = const $Child(1);
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Parent.named(')),
        reason:
            r'whether $Child mirrored its unnamed constructor is that '
            'class\'s decision, so this one cannot splice the call',
      );
    });

    test('a body factory (its statements are not mirrored)', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Counter {
  final int value;

  const $Counter({required this.value});

  factory $Counter.doubled(int base) => $Counter(value: base * 2);
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Counter.doubled(')),
        reason: 'only initializer lists and redirects are mirrored, not bodies',
      );
    });

    test('one named fromTrusted (the generated seam already exists)', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Seam {
  final int value;

  const $Seam({required this.value});

  const $Seam.fromTrusted(int value) : value = value;
}
''',
      });
      final declarations = RegExp(r'\n  (?:const )?Seam\.fromTrusted\(')
          .allMatches(out)
          .length;
      expect(
        declarations,
        1,
        reason: 'the generated boundary seam is the only fromTrusted',
      );
    });

    test('one whose name collides with a generated member', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Collide {
  final int value;

  const $Collide({required this.value});

  const $Collide.copyWith(int value) : value = value;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Collide.copyWith(')),
        reason:
            'the generated class already declares the `copyWith` carrier '
            'getter, and a named constructor shares its namespace',
      );
    });

    test('a redirect to a mirrored generative constructor', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Dangling {
  final int value;

  const $Dangling({required this.value});

  const $Dangling.checked(int value) : assert(value > 0), value = value;

  const factory $Dangling.alias(int value) = $Dangling.checked;
}
''',
      });
      // `checked` is a generative constructor with a positional plain
      // parameter and an initializer, so it IS mirrored; the redirect is
      // checked against it. Both appear.
      final tight = _tight(out);
      expect(
        tight,
        contains(
          'constDangling.checked(intvalue):assert(value>0),value=value;',
        ),
      );
      expect(
        tight,
        contains('constfactoryDangling.alias(intvalue)=Dangling.checked;'),
      );
    });

    test('a redirect to a target the generated class does not have', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Orphan {
  final int value;

  $Orphan(this.value);

  factory $Orphan.alias(int value) = $Orphan;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Orphan.alias(')),
        reason:
            'the unnamed non-const constructor is not mirrored (#823 covers '
            'only the const one), so the redirect target does not exist on the '
            'generated class',
      );
    });
  });

  group('#1169 the mirror is value-archetype only', () {
    test('an entity keeps its named constructor to itself', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
final class $Row {
  final String id;

  const $Row({required this.id});

  const $Row.seeded() : id = 'x';
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('Row.seeded(')),
        reason: 'issue #1169 asks for the value archetype',
      );
    });
  });

  group('#1169 the mirrored constructors are usable', () {
    test('a caller builds the value through both named constructors', () async {
      final (_, body) = await _compose({'nodes.dart': _configShape});
      final fixture = _probe({
        // The composed fragment is the generated part only; the library-level
        // declarations the spec's defaults name live beside it, exactly as
        // they do in the spec's own library.
        'emitted.dart':
            "$_annotationImport\n"
            'class ZfaMarketContext {\n'
            '  const ZfaMarketContext();\n'
            '}\n'
            'const zfaDefaultMarket = ZfaMarketContext();\n'
            '$body',
        'caller.dart':
            "import 'emitted.dart';\n"
            'void main() {\n'
            '  const ZuraffaCommerceConfig first = ZuraffaCommerceConfig.mockFirst();\n'
            '  if (first.vendureEndpoint != null) {\n'
            "    throw StateError('mockFirst must clear the endpoint');\n"
            '  }\n'
            '  final ZuraffaCommerceConfig live = ZuraffaCommerceConfig.liveVendure(\n'
            "    vendureEndpoint: Uri.parse('https://shop.example'),\n"
            '  );\n'
            "  if (live.vendureEndpoint?.host != 'shop.example') {\n"
            "    throw StateError('liveVendure lost its endpoint');\n"
            '  }\n'
            '}\n',
      });
      final analyze = Process.runSync('dart', [
        'analyze',
        '--fatal-infos',
        'lib',
      ], workingDirectory: fixture.path);
      expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
      final run = Process.runSync('dart', [
        'run',
        'lib/caller.dart',
      ], workingDirectory: fixture.path);
      expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    }, timeout: const Timeout(Duration(minutes: 6)));
  });
}
