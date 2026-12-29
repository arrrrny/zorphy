import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

void main() {
  group('@ZorphyRedacted (zorphy#969)', () {
    /// Resolves [source] the way the generator sees it.
    Future<PolymorphicIr> resolve(String source) async {
      final root = Directory('test/.resolver_969_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      final path = '${fixture.path}/nodes.dart';
      File(path).writeAsStringSync(source);
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      final ir = HierarchyResolver.resolveLibrary(resolved.element);
      await collection.dispose();
      return ir;
    }

    test('a declared field carries the flag from its getter or its '
        'declaring field', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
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
''',
      );

      final cookie = ir.nodeFor(r'$CookieRecord')!;
      expect(
        {for (final f in cookie.fields) f.name: f.isRedacted},
        {'value': true},
      );
      final credential = ir.nodeFor(r'$Credential')!;
      expect(
        {for (final f in credential.fields) f.name: f.isRedacted},
        {'password': true},
      );
    });

    test('a field-formal parameter carries the flag to its field', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$TokenRecord {
  final String user;
  final String token;

  const \$TokenRecord({
    required this.user,
    @ZorphyRedacted() required this.token,
  });
}
''',
      );

      final record = ir.nodeFor(r'$TokenRecord')!;
      expect(
        {for (final f in record.fields) f.name: f.isRedacted},
        {'user': false, 'token': true},
      );
    });
  });

  group('@ZorphyIndex placement and components (zorphy#996)', () {
    Future<PolymorphicIr> resolve(String source) async {
      final root = Directory('test/.resolver_index_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      final path = '${fixture.path}/nodes.dart';
      File(path).writeAsStringSync(source);
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      final ir = HierarchyResolver.resolveLibrary(resolved.element);
      await collection.dispose();
      return ir;
    }

    List<ZorphyDiagnosticCode> codes(PolymorphicIr ir) => [
      for (final d in ir.diagnostics) d.code,
    ];

    test('an index with no valid component is ZORPHY_E007', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([])
abstract class \$Listing {
  String get id;
}
''',
      );
      expect(codes(ir), contains(ZorphyDiagnosticCode.e007InvalidIndex));
    });

    test('a non-Symbol component is ZORPHY_E007', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#id, 'sku'])
abstract class \$Listing {
  String get id;
}
''',
      );
      expect(codes(ir), contains(ZorphyDiagnosticCode.e007InvalidIndex));
    });

    test('a static-only component is ZORPHY_E007', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#sku)
abstract class \$Listing {
  String get id;
  static String get sku => '';
}
''',
      );
      expect(codes(ir), contains(ZorphyDiagnosticCode.e007InvalidIndex));
    });

    test('an index declared on a subtype is ZORPHY_E007', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Root {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#id)
abstract class \$Child implements \$Root {
  String get name;
}
''',
      );
      expect(codes(ir), contains(ZorphyDiagnosticCode.e007InvalidIndex));
    });

    test('a repeated component is ZORPHY_E007', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#id, #id])
abstract class \$Listing {
  String get id;
}
''',
      );
      expect(codes(ir), contains(ZorphyDiagnosticCode.e007InvalidIndex));
    });
  });

  group('an unresolved type keeps the source ? (zorphy#1013)', () {
    /// Resolves [source] the way the generator sees it.
    Future<PolymorphicIr> resolve(String source) async {
      final root = Directory('test/.resolver_1013_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      final path = '${fixture.path}/nodes.dart';
      File(path).writeAsStringSync(source);
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      final ir = HierarchyResolver.resolveLibrary(resolved.element);
      await collection.dispose();
      return ir;
    }

    test('a nullable field typed by a not-yet-generated archetype stays '
        'nullable', () async {
      // On the first build after a v2 -> v3 migration the part that declares
      // `RetryStrategy` does not exist yet, so the analyzer resolves the type
      // as InvalidType (nullability suffix `none`). The author still wrote
      // `?`, and v2 kept it nullable.
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$RetryStrategy {
  int get attempts;
}

@ZorphyValue()
abstract class \$ClientConfig {
  RetryStrategy? get retry => null;
  String get host;
}
''',
      );

      final config = ir.nodeFor(r'$ClientConfig')!;
      final retry = config.fields.singleWhere((f) => f.name == 'retry');
      expect(retry.type, 'RetryStrategy');
      expect(retry.isNullable, isTrue);
      expect(retry.emitsQuestionMark, isTrue);
      final host = config.fields.singleWhere((f) => f.name == 'host');
      expect(host.isNullable, isFalse);
    });

    test('a computed getter typed by a not-yet-generated archetype keeps '
        'its nullable return type', () async {
      // A computed getter (an override of an inherited getter with a body) is
      // emitted verbatim, so it has no separate nullability flag downstream:
      // the `?` must already be on the return type text. An unresolved type
      // reports suffix `none`, exactly like a field's, so reading only the
      // suffix declared `RetryStrategy get retry` over a body returning null.
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

abstract class ConfigBase {
  RetryStrategy? get retry;
}

@ZorphyValue()
abstract class \$ClientConfig implements ConfigBase {
  @override
  RetryStrategy? get retry => null;
  String get host;
}
''',
      );

      final config = ir.nodeFor(r'$ClientConfig')!;
      final retry = config.computedGetters.singleWhere(
        (g) => g.name == 'retry',
      );
      expect(retry.returnType, 'RetryStrategy?');
    });

    test('the source-text recovery also covers a field-form declaration and '
        'a nested type argument', () async {
      // `declaredTypeText` recovers an unresolved type from the source through
      // three shapes: a getter form (the test above), a FIELD declaration
      // (`_typeAt` -> FieldDeclaration) and an invalid type nested in a type
      // argument (`_containsInvalidType` descends into `List<...>`). The last
      // two behave correctly today; pin them so a change to the recovery
      // cannot regress them silently.
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$ClientConfig {
  RetryStrategy? stored;
  List<RetryStrategy>? many;
  String get host;
}
''',
      );

      final config = ir.nodeFor(r'$ClientConfig')!;
      final stored = config.fields.singleWhere((f) => f.name == 'stored');
      expect(stored.type, 'RetryStrategy');
      expect(stored.isNullable, isTrue);
      final many = config.fields.singleWhere((f) => f.name == 'many');
      expect(many.type, 'List<RetryStrategy>');
      expect(many.isNullable, isTrue);
    });
  });

  group('nested wire types (zorphy#1035)', () {
    Future<PolymorphicIr> resolve(String source) async {
      final root = Directory('test/.resolver_1035_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      final path = '${fixture.path}/nodes.dart';
      File(path).writeAsStringSync(source);
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      final ir = HierarchyResolver.resolveLibrary(resolved.element);
      await collection.dispose();
      return ir;
    }

    test(
      'a wire type is recorded, a generic or non-wire fromWire is not',
      () async {
        final ir = await resolve(
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          '''
part 'nodes.zorphy.dart';

class TaskStatus {
  static ZorphyBoundaryResult<TaskStatus> fromWire(Map<String, dynamic> raw) =>
      throw UnimplementedError();
}

class Box<T> {
  static ZorphyBoundaryResult<Box<T>> fromWire<T>(Map<String, dynamic> raw) =>
      throw UnimplementedError();
}

class Filter<T> {
  static Filter<T> fromWire<T>(Map<String, dynamic> wire) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Order {
  TaskStatus get status;
  List<TaskStatus?> get statuses;
  Box<TaskStatus> get box;
  Filter<int> get filter;
}
''',
        );

        final order = ir.nodeFor(r'$Order')!;
        Set<String> wireOf(String name) =>
            order.fields.singleWhere((f) => f.name == name).wireElementTypes;
        expect(wireOf('status'), {'TaskStatus'});
        // A nullable element records its `?`-stripped name.
        expect(wireOf('statuses'), {'TaskStatus'});
        // A generic wire type is fail-closed: its codec needs per-parameter
        // codecs the node paths cannot forward, and `Box<T>.fromWire` is not
        // valid Dart. The nested `TaskStatus` argument is still walked (it is a
        // wire type of its own), but the generic `Box<TaskStatus>` is not
        // recorded as the field's codec.
        expect(wireOf('box'), isNot(contains('Box<TaskStatus>')));
        // A `fromWire` that is not the Zorphy wire contract is not a wire type.
        expect(wireOf('filter'), isEmpty);
      },
    );
  });

  group('imported intent payloads (#1272)', () {
    Future<PolymorphicIr> resolve(Map<String, String> sources) async {
      final root = Directory('test/.resolver_1272_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      for (final entry in sources.entries) {
        File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
      }
      final path = '${fixture.path}/intents.dart';
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      final ir = HierarchyResolver.resolveLibrary(resolved.element);
      await collection.dispose();
      return ir;
    }

    const header =
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

    test(
      'an imported \$ZorphyValue and \$ZorphyUnion are encodable payloads',
      () async {
        final ir = await resolve({
          'contract.dart':
              '$header'
              "part 'contract.zorphy.dart';\n"
              '@ZorphyValue()\n'
              'abstract class \$Key {\n'
              '  String get id;\n'
              '}\n'
              '@ZorphyUnion()\n'
              'abstract class \$Outcome {\n'
              '  factory \$Outcome.ok() = \$OutcomeOk;\n'
              '}\n'
              'class \$OutcomeOk implements \$Outcome {\n'
              '  const \$OutcomeOk();\n'
              '}\n',
          'intents.dart':
              '$header'
              "import 'contract.dart';\n"
              "part 'intents.zorphy.dart';\n"
              '@ZorphyIntent(replaySafe: true)\n'
              'abstract class \$Cmd {\n'
              '  Key get key;\n'
              '  Key? get maybeKey;\n'
              '  List<Key> get keys;\n'
              '  Map<String, Key> get byName;\n'
              '  Outcome get outcome;\n'
              '}\n',
        });
        expect(ir.diagnostics.map((d) => d.codeName), isEmpty);
        expect(
          {
            for (final field in ir.rootFor('Cmd')!.fields)
              field.name: field.hasCanonicalCommandForm,
          },
          {
            'key': true,
            'maybeKey': true,
            'keys': true,
            'byName': true,
            'outcome': true,
          },
        );
      },
    );

    test('a union root is a payload only when EVERY variant is one', () async {
      final ir = await resolve({
        'contract.dart':
            '$header'
            "part 'contract.zorphy.dart';\n"
            '@ZorphyUnion()\n'
            'abstract class \$Mixed {\n'
            '  factory \$Mixed.ok() = \$MixedOk;\n'
            '  factory \$Mixed.bad() = \$MixedBad;\n'
            '}\n'
            'class \$MixedOk implements \$Mixed {\n'
            '  const \$MixedOk();\n'
            '}\n'
            'class \$MixedBad implements \$Mixed {\n'
            '  dynamic get anything;\n'
            '}\n',
        'intents.dart':
            '$header'
            "import 'contract.dart';\n"
            "part 'intents.zorphy.dart';\n"
            '@ZorphyIntent(replaySafe: true)\n'
            'abstract class \$MixedCmd {\n'
            '  Mixed get mixed;\n'
            '}\n',
      });
      expect(
        {
          for (final field in ir.rootFor('MixedCmd')!.fields)
            field.name: field.hasCanonicalCommandForm,
        },
        {'mixed': false},
        reason: 'the second variant is not a payload, so the union is not',
      );
    });

    test(
      'dynamic is rejected at every position, like canonical_json',
      () async {
        final ir = await resolve({
          'intents.dart':
              '$header'
              "part 'intents.zorphy.dart';\n"
              '@ZorphyIntent(replaySafe: true)\n'
              'abstract class \$Cmd {\n'
              '  dynamic get anything;\n'
              '  List<dynamic> get many;\n'
              '  Map<String, dynamic> get byKey;\n'
              '}\n',
        });
        expect(ir.diagnostics.map((d) => d.codeName), contains('ZORPHY_E004'));
        expect(
          {
            for (final field in ir.rootFor('Cmd')!.fields)
              field.name: field.hasCanonicalCommandForm,
          },
          {'anything': false, 'many': false, 'byKey': false},
        );
      },
    );

    test('a generic value payload is fail-closed', () async {
      final ir = await resolve({
        'contract.dart':
            '$header'
            "part 'contract.zorphy.dart';\n"
            '@ZorphyValue()\n'
            'abstract class \$Box<T> {\n'
            '  T get value;\n'
            '}\n',
        'intents.dart':
            '$header'
            "import 'contract.dart';\n"
            "part 'intents.zorphy.dart';\n"
            '@ZorphyIntent(replaySafe: true)\n'
            'abstract class \$Cmd {\n'
            '  Box<int> get box;\n'
            '}\n',
      });
      expect(
        ir.diagnostics.map((d) => d.codeName),
        contains('ZORPHY_E004'),
        reason: 'a generic root has no addressable fromWire',
      );
    });
  });
  group('intent digest identity phase (zorphy#1273)', () {
    Future<PolymorphicIr> resolve(String source) async {
      final root = Directory('test/.resolver_1273_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      final path = '${fixture.path}/nodes.dart';
      File(path).writeAsStringSync(source);
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      final ir = HierarchyResolver.resolveLibrary(resolved.element);
      await collection.dispose();
      return ir;
    }

    test('a scoped identity resolves with no digest diagnostic', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class \$ScopedIntent {
  String get target;
  String get requestSlots;
}
''',
      );

      expect(ir.nodeFor(r'$ScopedIntent')!.identityFields, ['target']);
      expect(
        ir.diagnostics.map((diagnostic) => diagnostic.code),
        isNot(contains(ZorphyDiagnosticCode.e009InvalidIntentIdentity)),
      );
      expect(
        ir.diagnostics.map((diagnostic) => diagnostic.code),
        isNot(contains(ZorphyDiagnosticCode.e010RedactedInDigest)),
      );
    });

    test('an invalid identity is reported through the public entry', () async {
      final ir = await resolve(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#missing])
abstract class \$BrokenIntent {
  String get target;
}
''',
      );

      expect(
        ir.diagnostics.map((diagnostic) => diagnostic.code),
        contains(ZorphyDiagnosticCode.e009InvalidIntentIdentity),
      );
    });
  });

  group('issue #1450 resolver fixes', () {
    /// Resolves [source] the way the generator sees it.
    Future<PolymorphicIr> resolve1450(String source) async {
      final root = Directory('test/.resolver_1450_tmp').absolute.path;
      Directory(root).createSync(recursive: true);
      final fixture = Directory(root).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      final path = '${fixture.path}/nodes.dart';
      File(path).writeAsStringSync(source);
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      final ir = HierarchyResolver.resolveLibrary(resolved.element);
      await collection.dispose();
      return ir;
    }

    test('reads a migrateWireName symbol into the resolver (issue #1450)', () async {
      // Fix 3: the supported `migrateWireName` (Symbol) form is parsed into a
      // resolvable upcaster name so the emitter returns a BOUND reference. The
      // function-tear-off form (`migrateWire:`) is deprecated in favor of this
      // symbol form (the parser cannot always extract a tear-off's qualified
      // name, and the emitter must never emit an unbound bare identifier).
      final ir = await resolve1450('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(migrateWireName: #upcastProduct, principalKey: #id)
abstract class \$Product {
  String get id;
}
''');
      final product = ir.nodeFor(r'$Product')!;
      expect(product.migrateWireName, 'upcastProduct');
    });

    test('an index path through an inherited field resolves '
        '(allSupertypes walk)', () async {
      // Fix 4d: `_instanceFieldType` must walk `allSupertypes`, so a dotted
      // index path whose first hop is an inherited field resolves instead of
      // reporting "has no instance getter".
      final ir = await resolve1450('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
class \$Inner {
  final String v;
  const \$Inner(this.v);
}

@ZorphyValue()
class \$Outer {
  final \$Inner inner;
  const \$Outer(this.inner);
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['inner.v'])
class \$Thing extends \$Outer {
  final String id;
  final String marker;
  const \$Thing({required \$Inner inner, required this.id, this.marker = ''})
      : super(inner);
}
''');
      final thing = ir.nodeFor(r'$Thing')!;
      final index = thing.indexes.single;
      final segments = index.pathSegments['inner.v'];
      expect(
        segments,
        isNotNull,
        reason: 'inherited hop "inner" must resolve through allSupertypes',
      );
      expect(segments!.map((s) => s.name), ['inner', 'v']);
    });

    test('a nested index through a concrete value type resolves', () async {
      // Fix 4b: a concrete generated @ZorphyValue used as a path container is
      // valid and must resolve, not be rejected as an unknown/sibling type.
      final ir = await resolve1450('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
class \$PriceCurrent {
  final String amount;
  const \$PriceCurrent(this.amount);
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.amount'])
class \$Thing {
  final \$PriceCurrent current;
  final String id;
  final String marker;
  const \$Thing(this.current, this.id, this.marker);
}
''');
      final thing = ir.nodeFor(r'$Thing')!;
      final index = thing.indexes.single;
      final segments = index.pathSegments['current.amount'];
      expect(
        segments,
        isNotNull,
        reason: 'concrete value container must resolve',
      );
      expect(segments!.map((s) => s.name), ['current', 'amount']);
    });

    test('a nested index through a sealed non-copyable intermediate is '
        'rejected, not emitted as .copyWith', () async {
      // Fix 4c: a sealed @ZorphyValue intermediate with no copyWith cannot be
      // rebuilt through, so the path must be rejected with a clear diagnostic
      // rather than accepted and emitted as a broken `.copyWith`.
      final ir = await resolve1450('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
sealed class \$Sealed {
  String get note;
  const \$Sealed();
}

@ZorphyValue()
class \$Leaf extends \$Sealed {
  final String note;
  const \$Leaf(this.note);
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['value.note'])
class \$Thing {
  final \$Sealed value;
  final String id;
  final String marker;
  const \$Thing(this.value, this.id, this.marker);
}
''');
      final thing = ir.nodeFor(r'$Thing')!;
      final index = thing.indexes.single;
      final resolved = index.pathSegments.containsKey('value.note');
      final rejected = ir.diagnostics.any(
        (d) => d.message.contains('copyWith') || d.message.contains('sealed'),
      );
      expect(
        !resolved || rejected,
        isTrue,
        reason:
            'sealed non-copyable intermediate must be rejected, not '
            'accepted for a .copyWith write bridge',
      );
    });
  });
}
