/// Self-verifying harness for `package:zorphy` covering `REQ-08`..`REQ-17`
/// from `EXAMPLE_PLAN.md`.
///
/// Run from `zorphy/example/`:
/// ```bash
/// dart pub get
/// dart run build_runner build
/// dart format --output=none --set-exit-if-changed .
/// dart analyze --fatal-infos
/// dart test
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:build/build.dart';
import 'package:code_builder/code_builder.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';
import 'package:zorphy/json_to_entity.dart' as j2e;
import 'package:zorphy/validator.dart';
import 'package:zorphy/zorphy.dart' as z;
import 'package:zorphy/zorphy_cli.dart' as cli;
// Cross-library `crosslib/use_circle.dart` is exercised in REQ-08 now that
// arrrrny/zorphy#1383 (fixed by #1391) emits extendable cross-library bases.
import 'package:zorphy_example/crosslib/base_shape.dart' show Shape;
import 'package:zorphy_example/crosslib/intermediate.dart' show Intermediate;
import 'package:zorphy_example/crosslib/circle.dart' show Circle;
import 'package:zorphy_example/crosslib/use_circle.dart' as crosslib;
import 'package:zorphy_example/main.dart' as main_ex;
import 'package:zorphy_example/v3_archetypes/v3_archetypes.dart' as v3;

final class _TaggingPlugin extends z.ZorphyPlugin {
  const _TaggingPlugin();

  @override
  Class transformClass(Class spec, z.PluginContext context) => spec.rebuild(
    (b) =>
        b.docs.add('/// Processed by TaggingPlugin for ${context.cleanName}'),
  );

  @override
  Class transformUnionRoot(Class spec, z.PluginContext context) =>
      spec.rebuild((b) => b.docs.add('/// Union root: ${context.cleanName}'));

  @override
  Class transformPatch(Class spec, z.PluginContext context) =>
      spec.rebuild((b) => b.docs.add('/// Patch: ${context.cleanName}'));

  @override
  Class transformDescriptor(Class spec, z.PluginContext context) =>
      spec.rebuild((b) => b.docs.add('/// Descriptor: ${context.cleanName}'));

  @override
  List<Directive> requiredImports(z.PluginContext context) => [
    Directive.import('dart:meta'),
  ];
}

Future<ProcessResult> _runDart(List<String> args, {String? workingDirectory}) =>
    Process.run(
      Platform.resolvedExecutable,
      args,
      workingDirectory: workingDirectory,
    );

String _zorphyRootDir() {
  final current = Directory.current.path;
  if (p.basename(current) == 'example' &&
      p.basename(p.dirname(current)) == 'zorphy') {
    return p.dirname(current);
  }
  return p.normalize(p.join(current, 'zorphy'));
}

void main() {
  final zorphyRoot = _zorphyRootDir();
  final passedReqs = <String>{};

  void markPass(String id, String title) {
    passedReqs.add(id);
    print('[PASS] $id: $title');
  }

  tearDownAll(() {
    if (passedReqs.length == 10) {
      print('ALL CHECKS PASSED');
    }
  });

  // ── REQ-08: Generated v3 Archetypes & Cross-Library Inheritance ────────────
  test('REQ-08: generated v3 archetypes & cross-library inheritance', () {
    // main.dart Task entity wire round-trip & null-safe copyWith.
    final task = main_ex.Task.fromTrusted(
      id: 't-1',
      title: 'Verify example',
      done: false,
    );
    final taskRestored = main_ex.Task.fromWire(task.toWire()).getOrThrow();
    expect(taskRestored, equals(task));

    // Notification + OrderNotification inheritance wire round-trip.
    final orderNotif = v3.OrderNotification.fromTrusted(
      id: 'n-1',
      title: 'Order shipped',
      orderId: 'o-9',
    );
    expect(
      v3.OrderNotification.fromWire(orderNotif.toWire()).getOrThrow(),
      equals(orderNotif),
    );
    expect(
      v3.Notification.fromWire(orderNotif.toWire()).getOrThrow(),
      isA<v3.OrderNotification>(),
    );

    // Composite principal key validateKey (valid vs null sku violation) and
    // copyWith clearing nullable sku to null.
    final validItem = v3.CatalogItem.fromTrusted(
      sellerId: 's-1',
      sku: 'sku-42',
      title: 'Widget',
    );
    expect(v3.CatalogItem.descriptor.validateKey(validItem).isOk, isTrue);
    final clearedItem = validItem.copyWith(sku: null);
    expect(clearedItem.sku, isNull);
    final partialKey = v3.CatalogItem.descriptor.validateKey(clearedItem);
    expect(partialKey.isOk, isFalse);
    expect(
      partialKey,
      isA<z.BoundaryErr<void>>().having(
        (e) => e.violations.map((v) => v.path),
        'violation paths',
        contains('/sku'),
      ),
    );

    // Product patch diff / apply / compose / invert laws.
    final p1 = v3.Product.fromTrusted(id: 'p-1', name: 'Old');
    final p2 = v3.Product.fromTrusted(id: 'p-1', name: 'New');
    final diff = v3.Product.descriptor.diff(p1, p2);
    expect(diff.apply(p1), equals(p2));
    expect(diff.invert(p1).apply(diff.apply(p1)), equals(p1));
    final p3 = v3.Product.fromTrusted(id: 'p-1', name: 'Final');
    final diff2 = v3.Product.descriptor.diff(p2, p3);
    expect(diff.compose(diff2).apply(p1), equals(p3));

    // Three-level entity hierarchy: Event -> SystemEvent -> DeployEvent.
    final deploy = v3.DeployEvent.fromTrusted(
      id: 'ev-1',
      source: 'ci',
      version: '3.11.6',
    );
    expect(v3.Event.fromWire(deploy.toWire()).getOrThrow(), equals(deploy));

    // State hierarchy + nested value.
    final readyState = v3.ReadyState.fromTrusted(
      label: 'ok',
      detail: 'all systems go',
    );
    expect(
      v3.UiState.fromWire(readyState.toWire()).getOrThrow(),
      equals(readyState),
    );

    // Union when / maybeWhen / sibling morphing.
    const loading = v3.Loading();
    final ready = loading.changeToReady(value: 'done');
    expect(
      ready.when<String>(loading: (_) => 'loading', ready: (r) => r.value),
      equals('done'),
    );
    expect(
      loading.maybeWhen<String>(
        ready: (r) => r.value,
        orElse: () => 'fallback',
      ),
      equals('fallback'),
    );

    // Cross-library inheritance is live: arrrrny/zorphy#1383 is fixed by #1391,
    // so use_circle.dart compiles and runs (Circle extends Intermediate extends
    // Shape across libraries, built with the inherited `color`).
    final Shape crossShape = crosslib.shape; // exercises use_circle.dart
    expect(crossShape, isA<Circle>());
    expect(crossShape, isA<Intermediate>());
    expect(crossShape, isA<Shape>());
    expect(crossShape.color, 'red'); // inherited field through the chain
    expect((crossShape as Circle).radius, 1.0); // Circle's own field

    // The same cross-library construction pattern, built explicitly.
    final Circle direct = Circle.fromTrusted(color: 'blue', radius: 2.5);
    expect(direct, isA<Shape>());
    expect(direct.color, 'blue');
    expect(direct.radius, 2.5);

    markPass(
      'REQ-08',
      'Generated v3 Archetypes (crosslib/use_circle exercised)',
    );
  });

  // ── REQ-09: builder.dart Production & Contract-Test Builders ───────────────
  test('REQ-09: builder factories and buildExtensions', () {
    final prodBuilder = zorphyBuilder(BuilderOptions.empty);
    expect(
      prodBuilder.buildExtensions.values.expand((v) => v),
      contains('.zorphy.dart'),
    );

    expect(
      () => zorphyBuilder(const BuilderOptions({'unknown_opt': true})),
      throwsArgumentError,
    );

    final directContractBuilder = ZorphyContractTestBuilder();
    final factoryContractBuilder = zorphyContractTestBuilder(
      const BuilderOptions({
        'type_overrides': {'CustomId': 'String'},
      }),
    );
    expect(
      directContractBuilder.buildExtensions,
      equals(factoryContractBuilder.buildExtensions),
    );
    expect(
      directContractBuilder.buildExtensions['^lib/{{}}.dart'],
      equals(['test/contracts/{{}}_zorphy_contract_test.dart']),
    );
    markPass('REQ-09', 'Builder Factories');
  });

  // ── REQ-10: json_to_entity.dart Inference API ──────────────────────────────
  test('REQ-10: json_to_entity inference for nested/nullable/list fields', () {
    final converter = j2e.JsonToEntity(prefixNested: true);
    final result = converter.parse({
      'id': 'u-1',
      'nickname?': null,
      'score': 42,
      'rating': 4.5,
      'active': true,
      'createdAt': '2026-12-27T10:00:00Z',
      'tags': ['dart', 'zorphy'],
      'emptyList': <Object?>[],
      'address': {'city': 'Istanbul', 'zip': '34000'},
      'items': [
        {'sku': 'A1', 'qty': 2},
      ],
    }, 'Order');

    expect(result, isA<j2e.JsonEntityResult>());
    final byName = <String, j2e.Field>{
      for (final f in result.fields) f.name: f,
    };
    expect(byName['id']!.fullType, equals('String'));
    expect(byName['nickname']!.nullable, isTrue);
    expect(byName['score']!.fullType, equals('int'));
    expect(byName['rating']!.fullType, equals('double'));
    expect(byName['active']!.fullType, equals('bool'));
    expect(byName['createdAt']!.fullType, equals('DateTime'));
    expect(byName['tags']!.fullType, equals('List<String>'));
    expect(byName['emptyList']!.fullType, equals('List<dynamic>'));
    expect(byName['address']!.fullType, equals(r'$OrderAddress'));
    expect(byName['items']!.fullType, equals(r'List<$OrderItem>'));
    expect(
      result.nested.map((n) => n.name),
      containsAll(['OrderAddress', 'OrderItem']),
    );

    // Known limitation (first-element inference, json_to_entity.dart:71-74):
    // a mixed numeric list [1, 2.5] infers List<int> and silently drops 2.5.
    // Recorded as a known limitation — not a correctness contract. If inference
    // ever returns List<num>, update this probe.
    final mixed = converter.parse({
      'values': [1, 2.5],
    }, 'MixedProbe');
    expect(
      mixed.fields.single.fullType,
      equals('List<int>'),
      reason:
          'known limitation: first-element inference drops 2.5 '
          '(documented in EXAMPLE_PLAN.md; not a correctness contract)',
    );
    markPass('REQ-10', 'JSON-to-Entity Inference');
  });

  // ── REQ-11: validator.dart AST Archetype Validator ─────────────────────────
  test('REQ-11: AST archetype validator diagnostics', () {
    const validator = ZorphyArchetypeValidator();
    const validSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'user.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
}
''';
    expect(
      validator.validateSource(validSource, filePath: 'lib/user.dart'),
      isEmpty,
    );

    // #1435 admitted Uri/Duration as canonical JSON on @ZorphyIntent; Payload
    // is still non-canonical and keeps ZORPHY_E004 covered here.
    const invalidSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyIntent()
abstract class BadIntent {
  Payload get when;
}
''';
    final diags = validator.validateSource(
      invalidSource,
      filePath: 'lib/bad_intent.dart',
    );
    expect(diags, isNotEmpty);
    final codes = diags.map((d) => d.code.codeName).toSet();
    expect(
      codes,
      containsAll([
        'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
        'ZORPHY_L0_MISSING_REPLAY_SAFE',
        'ZORPHY_E004',
        'ZORPHY_L0_MISSING_PART_DIRECTIVE',
      ]),
    );
    for (final d in diags) {
      expect(d.severity, equals(ZorphyDiagnosticSeverity.error));
      expect(d.render(), contains(d.codeName));
      expect(d.line, greaterThan(0));
    }

    // Syntax-error probe: must return diagnostics / handle cleanly without crashing.
    final broken = validator.validateSource(
      '@ZorphyEntity(principalKey: #id) abstract class {{{',
      filePath: 'lib/broken.dart',
      requirePartDirective: false,
    );
    expect(broken, isA<List<ZorphyDiagnostic>>());
    markPass('REQ-11', 'AST Archetype Validator');
  });

  // ── REQ-12: zorphy.dart Plugin API & Archetype/Naming Utils ────────────────
  test('REQ-12: plugin registry, ZorphyArchetype & NamingUtils', () {
    expect(
      z.ZorphyArchetype.values.map((a) => a.name).toSet(),
      equals({'entity', 'value', 'union', 'state', 'intent'}),
    );

    const context = z.PluginContext(
      archetype: z.ZorphyArchetype.entity,
      cleanName: 'Account',
      fields: [z.PluginField(name: 'id', type: 'String', isNullable: false)],
      isUnionRoot: false,
      isUnionVariant: false,
      principalKey: 'id',
      principalKeyFields: ['id'],
    );
    const registry = z.PluginRegistry([_TaggingPlugin()]);
    expect(registry.isEmpty, isFalse);

    final baseClass = Class((b) => b.name = 'Account');
    expect(
      registry.transformClass(baseClass, context).docs,
      contains('/// Processed by TaggingPlugin for Account'),
    );
    expect(
      registry.transformUnionRoot(baseClass, context).docs,
      contains('/// Union root: Account'),
    );
    expect(
      registry.transformPatch(baseClass, context).docs,
      contains('/// Patch: Account'),
    );
    expect(
      registry.transformDescriptor(baseClass, context).docs,
      contains('/// Descriptor: Account'),
    );
    expect(registry.requiredImports(context), hasLength(1));

    // NamingUtils edge conversions. Matches documented per-uppercase behavior
    // (e.g. HTTPServer -> h_t_t_p_server).
    expect(
      z.NamingUtils.toSnakeCase('UserProfileID'),
      equals('user_profile_i_d'),
    );
    expect(z.NamingUtils.toPascalCase('user_profile'), equals('UserProfile'));
    expect(z.NamingUtils.toCamelCase('user_profile'), equals('userProfile'));
    expect(z.NamingUtils.singularize('categories'), equals('category'));
    expect(z.NamingUtils.isPrimitiveType('String'), isTrue);
    expect(z.NamingUtils.isContainerType('List'), isTrue);
    expect(z.NamingUtils.isContainerType('List<String>'), isFalse);
    expect(
      z.NamingUtils.extractTypeReferences('Map<String, List<OrderItem>>'),
      contains('OrderItem'),
    );
    markPass('REQ-12', 'Plugin API & Archetype/Naming Utils');
  });

  // ── REQ-13: zorphy.dart V2->V3 Migration Library API ───────────────────────
  test('REQ-13: V3Codemod, ArchetypeFacts & SubtypeDiagnostic', () {
    const v2Source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'legacy_user.zorphy.dart';

@Zorphy()
abstract class $LegacyUser {
  String get id;
  String get name;
}

@ZorphySealed()
abstract class $LegacyResult {}

final LegacyUser user = LegacyUser.fromJson({'id': '1', 'name': 'Ada'});
final raw = user.toJson();
''';
    final facts = z.V3Codemod.archetypeFactsIn(v2Source);
    expect(facts, isA<z.ArchetypeFacts>());
    expect(facts.declaredTypes, containsAll(['LegacyUser', 'LegacyResult']));

    const codemod = z.V3Codemod();
    final transformed = codemod.transform(
      v2Source,
      fileName: 'legacy_user.dart',
    );
    expect(transformed, contains('@ZorphyEntity'));
    expect(transformed, contains('@ZorphyUnion'));
    expect(transformed, isNot(contains('preset:')));
    expect(transformed, contains('fromWire'));
    expect(transformed, contains('toWire'));

    final diag = z.SubtypeDiagnostic(
      typeName: 'BadSub',
      supertype: 'LegacyRoot',
      offset: 0,
      line: 1,
      column: 1,
    );
    expect(diag.message, contains('BadSub'));
    expect(diag.remediation, isNotEmpty);
    markPass('REQ-13', 'V2->V3 Codemod Library API');
  });

  // ── REQ-14: zorphy_cli.dart Programmatic Entity/Enum Creator API ───────────
  test('REQ-14: programmatic EntityCreator models & packageVersion', () async {
    // The CLI must report the zorphy package version, not a stale literal.
    final packageVersion = File(p.join(zorphyRoot, 'pubspec.yaml'))
        .readAsStringSync()
        .split('\n')
        .firstWhere((line) => line.startsWith('version:'))
        .split(':')
        .last
        .trim();
    expect(cli.packageVersion, equals(packageVersion));
    final tempDir = Directory.systemTemp.createTempSync('zorphy_ex_creator_');
    try {
      final entitiesDir = p.join(tempDir.path, 'lib', 'entities');
      final creator = cli.EntityCreator(baseOutputDir: entitiesDir);

      final entityConfig = cli.EntityConfig(
        name: 'Invoice',
        kind: cli.ZorphyKind.entity,
        archetype: z.ZorphyArchetype.entity,
        principalKey: 'id',
        fields: [
          cli.FieldDefinition.parse('id:String'),
          cli.FieldDefinition.parse('total:double'),
          cli.FieldDefinition.parse('note:String?'),
        ],
        indexes: [cli.IndexDefinition.parse('total')],
      );
      final cli.EntityResult entityRes = await creator.create(entityConfig);
      expect(entityRes.isSuccess, isTrue);
      expect(entityRes.content, contains('@ZorphyEntity'));
      expect(entityRes.content, contains("part 'invoice.zorphy.dart';"));
      expect(entityRes.content, isNot(contains("part 'invoice.g.dart';")));

      final unionConfig = cli.EntityConfig(
        name: 'PaymentState',
        archetype: z.ZorphyArchetype.union,
        variants: [
          cli.UnionVariantDefinition(name: 'Pending'),
          cli.UnionVariantDefinition(
            name: 'Paid',
            fields: [cli.FieldDefinition.parse('receipt:String')],
          ),
        ],
      );
      final unionRes = await creator.create(unionConfig);
      expect(unionRes.isSuccess, isTrue);
      expect(unionRes.content, contains('@ZorphyUnion'));

      final inlineSubs = await creator.generateInlineSubtypes(
        cli.EntityConfig(
          name: 'Shape',
          isSealed: true,
          explicitSubtypes: const ['Dot'],
        ),
        {
          'Dot': [cli.FieldDefinition.parse('x:double')],
        },
      );
      expect(inlineSubs.single, isA<cli.SubtypeResult>());
      expect(inlineSubs.single.className, equals('Dot'));

      final cli.EnumResult enumRes = await creator.createEnum(
        cli.EnumConfig(
          name: 'OrderStatus',
          values: const ['pending', 'paid:PAID'],
        ),
      );
      expect(enumRes.isSuccess, isTrue);
      expect(enumRes.content, contains('enum OrderStatus'));
      // #1455: the boundary codec addresses enum values by their Dart member
      // (.name), so member:wire pairs emit plain members with no @JsonValue.
      expect(enumRes.content, contains('pending'));
      expect(enumRes.content, contains('paid'));
      expect(enumRes.content, isNot(contains('JsonValue')));
      expect(enumRes.content, isNot(contains('json_annotation')));
      markPass('REQ-14', 'CLI Models & Entity Creator API');
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  });

  // ── REQ-15: zorphy_cli.dart Validation, Doctor & VersionChecker ────────────
  test(
    'REQ-15: ProjectValidator, DoctorService & VersionChecker offline',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('zorphy_ex_svc_');
      try {
        File(p.join(tempDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: sample_app
environment:
  sdk: ">=3.13.0 <4.0.0"
dependencies:
  zorphy_annotation: ^3.11.8
dev_dependencies:
  zorphy: ^3.11.8
  build_runner: ^2.17.2
''');
        final entityDir = Directory(p.join(tempDir.path, 'lib'))..createSync();
        File(p.join(entityDir.path, 'item.dart')).writeAsStringSync(r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'item.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Item {
  String get id;
}
''');
        final generatedPath = p.join(entityDir.path, 'item.zorphy.dart');
        File(generatedPath).writeAsStringSync('// generated clean part\n');

        // ProjectValidator on clean project.
        final validator = cli.ProjectValidator(projectDir: tempDir.path);
        final cli.ValidationResult valResult = validator.validate();
        expect(valResult.hasErrors, isFalse);
        final sampleFinding = cli.ValidationFinding(
          message: 'ok',
          severity: cli.ValidationSeverity.info,
        );
        expect(sampleFinding.severity, equals(cli.ValidationSeverity.info));

        // DoctorService with offline fake seams.
        final cli.FindGeneratedFilesFunction findFiles = (
          dir, {
          sourceDirs = const ['lib'],
        }) => [generatedPath];
        final cli.DeleteFileFunction deleteFile = (_) => true;
        final cli.DoctorProcessRunner fakeDoctorRunner = (
          exe,
          args, {
          workingDirectory,
        }) async => ProcessResult(1, 0, 'built ok', '');
        final cli.ReadFileFunction readFile = (_) =>
            '// clean generated output';

        final doctor = cli.DoctorService(
          projectDir: tempDir.path,
          findFiles: findFiles,
          deleteFile: deleteFile,
          processRunner: fakeDoctorRunner,
          readFile: readFile,
        );
        final cli.DoctorResult docResult = await doctor.run();
        expect(docResult.health, equals(cli.DoctorHealth.healthy));
        expect(docResult.deletedCount, equals(1));

        // VersionChecker with offline fake fetch & process runner. The fake
        // latest is one patch above the current version so the "update
        // available" path stays valid across version bumps.
        final currentCore =
            cli.packageVersion.split(RegExp(r'[-+]')).first.split('.');
        final latestVersion =
            '${currentCore[0]}.${currentCore[1]}.${int.parse(currentCore[2]) + 1}';
        final cli.FetchJsonFunction fakeFetch = (url, {timeout}) async =>
            jsonEncode({
              'latest': {'version': latestVersion},
            });
        final cli.RunProcessFunction fakeProc = (exe, args) async =>
            ProcessResult(2, 0, 'Activated zorphy $latestVersion', '');
        final checker = cli.VersionChecker(
          currentVersion: cli.packageVersion,
          fetchJson: fakeFetch,
          processRunner: fakeProc,
        );
        final cli.UpdateCheckResult check = await checker.checkForUpdate();
        expect(check.updateAvailable, isTrue);
        expect(check.latestVersion, equals(latestVersion));
        final cli.UpdateResult upd = await checker.performUpdate();
        expect(upd.success, isTrue);

        // Prerelease check probe: 3.11.6-dev.1 is NOT newer than 3.11.6.
        // Use a separate checker pinned to 3.11.6 so the synthetic same-base
        // prerelease boundary is not coupled to cli.packageVersion, which
        // would compare the running version against 3.11.6-dev.1 instead.
        final preChecker = cli.VersionChecker(
          currentVersion: '3.11.6',
          fetchJson: fakeFetch,
          processRunner: fakeProc,
        );
        final preCheck = preChecker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '3.11.6-dev.1'},
          },
        );
        expect(preCheck.updateAvailable, isFalse);
        markPass('REQ-15', 'CLI Validation, Doctor & Version Checker');
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    },
  );

  // ── REQ-16: zorphy CLI Subprocess Lifecycle ────────────────────────────────
  test('REQ-16: zorphy CLI subprocess lifecycle in temp project', () async {
    final cliSource = p.join(zorphyRoot, 'bin', 'zorphy_cli.dart');
    final tempDir = Directory.systemTemp.createTempSync('zorphy_ex_cli_');
    try {
      // Compile once to a temp kernel snapshot so 11 subprocess invocations
      // execute the real CLI entrypoint without re-JIT-compiling analyzer.
      final cliScript = p.join(tempDir.path, 'zorphy_cli.dill');
      final compileRes = await _runDart([
        'compile',
        'kernel',
        cliSource,
        '-o',
        cliScript,
      ]);
      expect(compileRes.exitCode, equals(0), reason: '${compileRes.stderr}');
      File(p.join(tempDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: cli_temp_app
environment:
  sdk: ">=3.13.0 <4.0.0"
dependencies:
  zorphy_annotation: ^3.11.8
dev_dependencies:
  zorphy: ^3.11.8
  build_runner: ^2.17.2
''');
      final entitiesDir = p.join(tempDir.path, 'lib', 'entities');

      final helpRes = await _runDart([
        cliScript,
        '--help',
      ], workingDirectory: tempDir.path);
      expect(helpRes.exitCode, equals(0), reason: '${helpRes.stderr}');

      final createRes = await _runDart([
        cliScript,
        'create',
        '--name',
        'Book',
        '--archetype',
        'entity',
        '--field',
        'id:String',
        '--field',
        'title:String',
        '--output',
        entitiesDir,
      ], workingDirectory: tempDir.path);
      expect(createRes.exitCode, equals(0), reason: '${createRes.stderr}');

      final newRes = await _runDart([
        cliScript,
        'new',
        '--name',
        'Author',
        '--output',
        entitiesDir,
      ], workingDirectory: tempDir.path);
      expect(newRes.exitCode, equals(0), reason: '${newRes.stderr}');

      final enumRes = await _runDart([
        cliScript,
        'enum',
        '--name',
        'Genre',
        '--value',
        'fiction',
        '--value',
        'sciFi',
        '--output',
        entitiesDir,
      ], workingDirectory: tempDir.path);
      expect(enumRes.exitCode, equals(0), reason: '${enumRes.stderr}');

      final addFieldRes = await _runDart([
        cliScript,
        'add-field',
        '--name',
        'Book',
        '--field',
        'pages:int',
        '--output',
        entitiesDir,
      ], workingDirectory: tempDir.path);
      expect(addFieldRes.exitCode, equals(0), reason: '${addFieldRes.stderr}');
      final bookFile = File(p.join(entitiesDir, 'book', 'book.dart'))
          .readAsStringSync();
      expect(bookFile, contains('int get pages;'));

      // Nested from-json: the #1385 fix landed (FromJsonCommand now generates
      // nested entity files and maps null to Object?), so exercise the nested
      // path directly — same fixture shape as the package regression test.
      final jsonFile = File(p.join(tempDir.path, 'review.json'))
        ..writeAsStringSync(
          '{"id":"1","address":{"city":"Izmir"},"items":[{"sku":"A1"}],"note":null}',
        );
      final fromJsonRes = await _runDart([
        cliScript,
        'from-json',
        jsonFile.path,
        '--name',
        'Review',
        '--output',
        entitiesDir,
      ], workingDirectory: tempDir.path);
      expect(fromJsonRes.exitCode, equals(0), reason: '${fromJsonRes.stderr}');
      // The nested entities the root imports are generated alongside the root.
      expect(
        File(p.join(entitiesDir, 'review_address', 'review_address.dart'))
            .existsSync(),
        isTrue,
        reason: 'review_address/review_address.dart must be generated',
      );
      expect(
        File(p.join(entitiesDir, 'review_item', 'review_item.dart'))
            .existsSync(),
        isTrue,
        reason: 'review_item/review_item.dart must be generated',
      );
      final reviewSource = File(p.join(entitiesDir, 'review', 'review.dart'))
          .readAsStringSync();
      // A null JSON value is an allowed `Object?` inference, never `dynamic?`.
      expect(reviewSource, contains('Object? get note;'));
      expect(reviewSource, isNot(contains('dynamic? get note;')));

      final listRes = await _runDart([
        cliScript,
        'list',
        '--output',
        entitiesDir,
      ], workingDirectory: tempDir.path);
      expect(listRes.exitCode, equals(0), reason: '${listRes.stderr}');
      expect(listRes.stdout.toString(), contains('Book'));

      // Validate: build_runner was not run in the temp dir, so the generated
      // parts are legitimately missing. Accept exit 0, or exit 1 ONLY with the
      // expected missing-generated-file finding — never an arbitrary rejection
      // (finding: REQ-16).
      final validateRes = await _runDart([
        cliScript,
        'validate',
        '--dir',
        tempDir.path,
      ], workingDirectory: tempDir.path);
      if (validateRes.exitCode != 0) {
        final validateOut = '${validateRes.stdout}${validateRes.stderr}';
        expect(
          validateOut,
          contains('Generated file'),
          reason: 'validate rejected for an unexpected reason: $validateOut',
        );
        expect(
          validateOut,
          contains('does not exist'),
          reason: 'expected the missing-generated-file finding: $validateOut',
        );
      }

      final doctorRes = await _runDart([
        cliScript,
        'doctor',
        '--dir',
        tempDir.path,
        '--dry-run',
      ], workingDirectory: tempDir.path);
      expect(doctorRes.exitCode, equals(0), reason: '${doctorRes.stderr}');

      final buildHelpRes = await _runDart([cliScript, 'build', '--help']);
      expect(buildHelpRes.exitCode, equals(0));

      final selfUpdateHelpRes = await _runDart([
        cliScript,
        'self-update',
        '--help',
      ]);
      expect(selfUpdateHelpRes.exitCode, equals(0));

      // Missing mandatory arg exits non-zero with clear stderr.
      final badRes = await _runDart([cliScript, 'create']);
      expect(badRes.exitCode, isNot(equals(0)));
      expect(badRes.stderr.toString(), isNotEmpty);
      markPass('REQ-16', 'zorphy CLI Subprocess Suite');
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  // ── REQ-17: zorphy_mcp_server & migrate_v3 CLI Subprocesses ────────────────
  test('REQ-17: zorphy_mcp_server JSON-RPC & migrate_v3 CLI', () async {
    final mcpScript = p.join(zorphyRoot, 'bin', 'zorphy_mcp_server.dart');
    final migrateSource = p.join(zorphyRoot, 'bin', 'migrate_v3.dart');
    final tempDir = Directory.systemTemp.createTempSync('zorphy_ex_mcp_');
    try {
      final migrateScript = p.join(tempDir.path, 'migrate_v3.dill');
      final compileMigrate = await _runDart([
        'compile',
        'kernel',
        migrateSource,
        '-o',
        migrateScript,
      ]);
      expect(
        compileMigrate.exitCode,
        equals(0),
        reason: '${compileMigrate.stderr}',
      );
      // Create a minimal entity directory for list_entities.
      final entitiesDir = Directory(p.join(tempDir.path, 'entities'))
        ..createSync();
      File(p.join(entitiesDir.path, 'ping.dart')).writeAsStringSync(r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'ping.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Ping {
  String get id;
}
''');

      // Exercise MCP server over stdio JSON-RPC (with tempDir as workspace root)
      // and close stdin cleanly.
      final proc = await Process.start(Platform.resolvedExecutable, [
        mcpScript,
      ], workingDirectory: tempDir.path);
      final stdoutLines = proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .toList();
      final stderrFuture = proc.stderr.transform(utf8.decoder).join();

      final requests = [
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': <String, Object?>{},
        },
        {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'},
        {
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': {
            'name': 'list_entities',
            'arguments': {'directory': 'entities'},
          },
        },
      ];
      for (final req in requests) {
        proc.stdin.writeln(jsonEncode(req));
      }
      await proc.stdin.close();

      final exitCode = await proc.exitCode.timeout(
        const Duration(seconds: 120),
      );
      final lines = await stdoutLines;
      await stderrFuture;
      expect(exitCode, equals(0));
      expect(lines, hasLength(3));

      final toolsResp = jsonDecode(lines[1]) as Map<String, Object?>;
      final resultObj = toolsResp['result'] as Map<String, Object?>;
      final tools = (resultObj['tools'] as List<Object?>)
          .cast<Map<String, Object?>>()
          .map((t) => t['name'] as String)
          .toSet();
      expect(
        tools,
        equals({
          'create_entity',
          'create_enum',
          'add_field',
          'list_entities',
          'migrate_v3',
          'new_entity',
          'create_entity_from_json',
          'build',
          'validate',
          'doctor',
        }),
      );
      expect(lines[2], contains('Ping'));

      // migrate_v3 --version, --help, zero-args, dry-run, and --apply.
      final verRes = await _runDart([migrateScript, '--version']);
      expect(verRes.exitCode, equals(0));
      expect(verRes.stdout.toString(), contains('migrate_v3'));

      final helpRes = await _runDart([migrateScript, '--help']);
      expect(helpRes.exitCode, equals(0));

      final noArgRes = await _runDart([migrateScript]);
      expect(noArgRes.exitCode, isNot(equals(0)));

      final v2File = File(p.join(tempDir.path, 'legacy.dart'));
      const originalV2 = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'legacy.zorphy.dart';

@Zorphy()
abstract class $LegacyItem {
  String get id;
}
''';
      v2File.writeAsStringSync(originalV2);

      final dryRes = await _runDart([migrateScript, v2File.path]);
      expect(dryRes.exitCode, equals(0), reason: '${dryRes.stderr}');
      expect(v2File.readAsStringSync(), equals(originalV2));

      final applyRes = await _runDart([migrateScript, v2File.path, '--apply']);
      expect(applyRes.exitCode, equals(0), reason: '${applyRes.stderr}');
      expect(v2File.readAsStringSync(), contains('@ZorphyEntity'));
      markPass('REQ-17', 'MCP Server & V3 Migration CLIs');
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
