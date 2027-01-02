// Cross-emitter regression for zorphy#969: a field carrying
// `@ZorphyRedacted()` must never be printed verbatim by the generated
// `toString()`.
//
// The fixture is composed through the real pipeline (resolver -> IR ->
// composer -> emitter), so the assertion pins the WHOLE path a cookie's
// bearer secret travels. An emitter-only fix that loses the flag in the
// composer fails here too, and both declaration forms a consumer may write
// (`String get value;` on an abstract class, `final String password;` on a
// concrete one) are covered because the resolver reads the annotation from
// the getter and from the declaring field respectively.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

import '../support/probe_analysis_options.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Composes the generated library for [source] through the real pipeline.
Future<String> _compose(String source) async {
  final root = Directory('test/.redacted_969_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

const _source = r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $CookieRecord {
  String get name;

  @ZorphyRedacted()
  String get value;
}

@ZorphyValue()
class $Credential {
  final String user;

  @ZorphyRedacted()
  final String password;

  const $Credential({required this.user, required this.password});
}

@ZorphyValue()
abstract class $PublicRecord {
  String get visible;
}
''';

/// A `@ZorphyValue` with every collection kind, and a nullable map (#1040):
/// a value object is immutable, so each snapshot must be unmodifiable.
const _valueCollectionSource = r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $RequestHeaders {
  Map<String, String> get headers;
  List<String> get tags;
  Set<int> get codes;
  Map<String, int>? get counters;
}
''';

/// The same field shape on an entity, which keeps the mutable defensive copy
/// of #284.
const _entityCollectionSource = r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $RequestHeaders {
  String get id;
  Map<String, String> get headers;
}
''';

/// A COMPOSITE principal key (#997): the root declares one key record, and
/// `sku` is nullable so the record component carries the source `?`.
const _compositeSource = r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class $CatalogItem {
  String get sellerId;

  String? get sku;
}
''';

// A NON-`$` interface declared by the spec (`Exception`) used to be kept on
// the IR but dropped when the concrete class was shaped. A wire-safe error
// value that is an `Exception` in the spec must stay catchable as one, or
// `on Exception` silently misses it.
const _declaredInterfaceSource = r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $PluginFailure implements Exception {
  final String message;
  final List<String> details;

  const $PluginFailure({required this.message, this.details = const <String>[]});
}
''';

/// A root that declares the interface and a leaf that repeats it: the leaf
/// inherits it through `extends`, so it must not re-declare it.
const _declaredInterfaceHierarchySource = r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $BaseError implements Exception {
  String get message;
}

@ZorphyValue()
final class $ChildError extends $BaseError implements Exception {
  @override
  final String message;
}
''';

/// A spec that declares interfaces the emitter ALREADY adds (the wire
/// capability) beside a generic one (`Tagged<int>`). The generated class
/// must carry each exactly once, or Dart rejects it with
/// `implements_repeated`.
const _declaredInterfaceDuplicateSource = r'''
part 'nodes.zorphy.dart';

abstract interface class Tagged<T> {}

@ZorphyValue()
final class $DuplicateFailure
    implements Exception, ZorphyBoundedWireEncodable, Tagged<int> {
  final String message;

  const $DuplicateFailure({required this.message});
}
''';

/// Creates a probe package depending on this checkout's annotations, writes
/// [files] under `lib/`, and returns the fixture path.
Directory _probe(Map<String, String> files) {
  final probe = Directory('test/.declared_interfaces_analyze').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_declared_interfaces\n'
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

void main() {
  group('zorphy#969 — a @ZorphyRedacted() field is never printed', () {
    late String out;

    setUpAll(() async {
      out = await _compose(_annotationImport + _source);
    });

    test('a redacted getter is masked in toString', () {
      expect(out, contains('value: <redacted>'));
      expect(
        out,
        isNot(contains(r'value: ${value}')),
        reason: 'the bearer secret is interpolated into toString',
      );
    });

    test('a redacted real field is masked in toString', () {
      expect(out, contains('password: <redacted>'));
      expect(
        out,
        isNot(contains(r'password: ${password}')),
        reason: 'the password is interpolated into toString',
      );
    });

    test('an unredacted field still prints its value', () {
      expect(out, contains(r'name: ${name}'));
      expect(out, contains(r'user: ${user}'));
      expect(out, contains(r'visible: ${visible}'));
    });
  });

  group('boundSubtype generic bounds (generic split + recursion)', () {
    test('generic bases with equal arity recurse and compare type arguments',
        () {
      // polymorphic_class_emitter.dart 209-220: both sides generic with equal
      // bases and equal arity -> split the type args and recurse per argument.
      expect(
        PolymorphicClassEmitter.boundSubtype('Foo<Bar>', 'Foo<num>'),
        isFalse, // Bar is not <: num
      );
      expect(
        PolymorphicClassEmitter.boundSubtype('Foo<int>', 'Foo<num>'),
        isTrue, // int <: num
      );
      expect(
        PolymorphicClassEmitter.boundSubtype('Foo<Bar>', 'Baz<Bar>'),
        isFalse, // different bases (211)
      );
    });
  });

  group(
    'zorphy#969 — substituteFieldScope keeps the flag on a rebound type',
    () {
      test('rebinding a type parameter preserves every other property', () {
        const field = PolymorphicField(
          name: 'secret',
          type: 'T',
          isNullable: true,
          isRedacted: true,
          constructorDefault: '0',
          staticMemberNames: {'defaultSecret'},
        );

        final rebound = PolymorphicClassEmitter.substituteFieldScope(
          field,
          ['T'],
          ['U'],
        );

        expect(rebound.type, 'U');
        expect(rebound.isRedacted, isTrue);
        expect(rebound.name, 'secret');
        expect(rebound.isNullable, isTrue);
        expect(rebound.constructorDefault, '0');
        expect(rebound.staticMemberNames, {'defaultSecret'});
      });

      test('an unchanged type returns the same instance', () {
        const field = PolymorphicField(name: 'name', type: 'String');

        expect(
          identical(
            PolymorphicClassEmitter.substituteFieldScope(field, ['T'], ['U']),
            field,
          ),
          isTrue,
        );
      });
    },
  );

  group('zorphy#997 — a composite identity is one typed key record', () {
    late String out;

    setUpAll(() async {
      out = await _compose(_annotationImport + _compositeSource);
    });

    test('the root declares the key typedef in component order', () {
      expect(
        out,
        contains('typedef CatalogItemKey = ({String sellerId, String? sku});'),
      );
    });

    test('the archetype base takes the typed key, never the map', () {
      expect(out, contains('ZorphyEntityBase<CatalogItemKey>'));
      expect(out, isNot(contains('ZorphyEntityBase<Map<String, Object?>>')));
    });

    test('principalKey answers the component map the store keys by, '
        'not the record literal', () {
      final flat = out.replaceAll(RegExp(r'\s+'), ' ');
      expect(flat, contains('Map<String, Object?> get principalKey'));
      expect(flat, contains('<String, Object?>{'));
      expect(flat, contains("'sellerId': sellerId"));
      expect(flat, contains("'sku': sku"));
      // The #843 record literal is gone from the getter (issue #1392).
      expect(flat, isNot(contains('get principalKey => (sellerId: sellerId')));
    });
  });

  group('zorphy#1022 — a default is judged on CODE tokens, never prose', () {
    test('an archetype-looking default inside a string is kept', () {
      expect(
        PolymorphicClassEmitter.portableConstructorDefault(
          r"r'$Tier.'",
          selfLowered: 'Labeled',
          staticMemberNames: const {},
        ),
        r"r'$Tier.'",
      );
    });

    test('an own static anywhere in a compound default is refused', () {
      expect(
        PolymorphicClassEmitter.portableConstructorDefault(
          'fallback + 1',
          selfLowered: 'Compound',
          staticMemberNames: const {'fallback'},
        ),
        isNull,
      );
      expect(
        PolymorphicClassEmitter.portableConstructorDefault(
          'Compound.fallback + 1',
          selfLowered: 'Compound',
          staticMemberNames: const {'fallback'},
        ),
        isNull,
      );
    });

    test('another type qualified member is kept', () {
      expect(
        PolymorphicClassEmitter.portableConstructorDefault(
          'Tier.pro',
          selfLowered: 'Plan',
          staticMemberNames: const {'pro'},
        ),
        'Tier.pro',
      );
    });
  });

  group('zorphy#1040 — a value object snapshots collections unmodifiable', () {
    test('Map/List/Set fields are copied unmodifiable, a nullable one stays '
        'null', () async {
      final out = await _compose(_annotationImport + _valueCollectionSource);

      // `Map.of` copies but stays mutable, so `value.headers['x'] = 'y'` used
      // to mutate an already-built value object (#1040).
      expect(out, contains('Map<String, String>.unmodifiable(headers)'));
      expect(out, contains('List<String>.unmodifiable(tags)'));
      expect(out, contains('Set<int>.unmodifiable(codes)'));
      // dart_style wraps the nullable guard, so compare with whitespace
      // collapsed: the null stays null, the non-null is copied unmodifiable.
      expect(
        out.replaceAll(RegExp(r'\s+'), ' '),
        contains(
          'counters == null ? null : Map<String, int>.unmodifiable(counters);',
        ),
      );
      expect(out, isNot(contains('Map<String, String>.of(headers)')));
    });

    test('an entity aligns with the same unmodifiable snapshot (#1137)', () async {
      final out = await _compose(_annotationImport + _entityCollectionSource);

      // #284's mutable defensive copy let `entity.headers['x'] = 'y'` mutate an
      // already-built entity; #1137 aligns entity/state with the value policy.
      expect(out, contains('Map<String, String>.unmodifiable(headers)'));
      expect(out, isNot(contains('Map<String, String>.of(headers)')));
    });
  });

  group('a non-\$ declared interface survives on the concrete class', () {
    test(
      'the emitted class implements Exception beside the archetype base',
      () async {
        final out = await _compose(
          _annotationImport + _declaredInterfaceSource,
        );
        final tight = out.replaceAll(RegExp(r'\s+'), '');
        expect(
          tight,
          contains(
            'implementsZorphyValueBase,ZorphyBoundedWireEncodable,Exception',
          ),
          reason:
              'the spec declares `implements Exception`; dropping it means '
              '`on Exception` silently misses this value',
        );
      },
    );

    test('a built value is catchable as Exception', () async {
      final out = await _compose(_annotationImport + _declaredInterfaceSource);
      final fixture = _probe({
        'emitted.dart': '$_annotationImport\n$out',
        'caller.dart':
            "import 'emitted.dart';\n"
            'void main() {\n'
            "  final value = const PluginFailure(message: 'boom');\n"
            '  try {\n'
            '    throw value;\n'
            '  } on Exception {\n'
            '    return;\n'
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

    test('an interface the emitter already adds is not repeated', () async {
      final out = await _compose(
        _annotationImport + _declaredInterfaceDuplicateSource,
      );
      final tight = out.replaceAll(RegExp(r'\s+'), '');
      // `ZorphyBoundedWireEncodable` is added by the emitter itself, so the
      // spec's declaration must be deduped rather than emitted twice; the
      // generic `Tagged<int>` clause is re-declared verbatim.
      expect(
        tight,
        contains(
          'implementsZorphyValueBase,ZorphyBoundedWireEncodable,Exception,Tagged<int>{',
        ),
      );
      // The text assertion cannot see a compile error (`implements_repeated`
      // included), so analyze the emitted library too. `Tagged` is declared in
      // the parent library the generated part belongs to, so the probe carries
      // it beside the generated output exactly as a consumer's library would.
      final fixture = _probe({
        'emitted.dart':
            '$_annotationImport\n'
            'abstract interface class Tagged<T> {}\n'
            '$out',
      });
      final analyze = Process.runSync('dart', [
        'analyze',
        '--fatal-infos',
        'lib',
      ], workingDirectory: fixture.path);
      expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
    }, timeout: const Timeout(Duration(minutes: 6)));

    test(
      'a leaf does not repeat an interface its root already declares',
      () async {
        final out = await _compose(
          _annotationImport + _declaredInterfaceHierarchySource,
        );
        final tight = out.replaceAll(RegExp(r'\s+'), '');
        // The root declares it once...
        expect(
          tight,
          contains(
            'sealedclassBaseErrorimplementsZorphyValueBase,ZorphyBoundedWireEncodable,Exception',
          ),
        );
        // ...and the leaf inherits it through `extends BaseError`.
        expect(
          tight,
          contains(
            'finalclassChildErrorextendsBaseErrorimplementsZorphyValueBase,ZorphyBoundedWireEncodable{',
          ),
        );
      },
    );
  });
}
