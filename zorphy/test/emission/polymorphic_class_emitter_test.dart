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

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Composes the generated library for [source] through the real pipeline.
Future<String> _compose(String source) async {
  final root = Directory('test/.redacted_969_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() => fixture.deleteSync(recursive: true));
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

    test('principalKey answers the record literal', () {
      expect(
        out,
        contains(
          'CatalogItemKey get principalKey => '
          '(sellerId: sellerId, sku: sku);',
        ),
      );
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

    test('an entity keeps the mutable defensive copy (#284)', () async {
      final out = await _compose(_annotationImport + _entityCollectionSource);

      expect(out, contains('Map<String, String>.of(headers)'));
      expect(out, isNot(contains('Map<String, String>.unmodifiable(headers)')));
    });
  });
}
