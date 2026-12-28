import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Issue #385: the public CLI and MCP surfaces must scaffold the v3 archetype
/// contract, and the scaffold must survive the real build_runner pipeline.
void main() {
  final packageRoot = Directory.current.absolute;
  final packageConfig = p.join(
    packageRoot.path,
    '.dart_tool',
    'package_config.json',
  );
  late Directory fixture;
  late String entitiesDir;
  late String cliKernel;
  late String mcpKernel;

  Future<ProcessResult> runDart(
    List<String> arguments, {
    required String workingDirectory,
  }) {
    return Process.run(
      Platform.resolvedExecutable,
      arguments,
      workingDirectory: workingDirectory,
    );
  }

  Future<ProcessResult> runCli(
    List<String> arguments, {
    required String workingDirectory,
  }) {
    return runDart([
      '--packages=$packageConfig',
      cliKernel,
      ...arguments,
    ], workingDirectory: workingDirectory);
  }

  void expectSuccess(ProcessResult result, String operation) {
    expect(
      result.exitCode,
      0,
      reason: '$operation failed:\n${result.stdout}\n${result.stderr}',
    );
  }

  setUpAll(() async {
    fixture = await Directory.systemTemp.createTemp('issue_385_e2e_');
    entitiesDir = p.join(fixture.path, 'lib', 'src', 'domain', 'entities');
    final annotationPath = p
        .normalize(p.join(packageRoot.path, '..', 'zorphy_annotation'))
        .replaceAll(r'\', '/');
    File(p.join(fixture.path, 'pubspec.yaml')).writeAsStringSync('''
name: issue_385_e2e
environment:
  sdk: ">=3.12.0 <4.0.0"
dependencies:
  zorphy:
    path: ${packageRoot.path.replaceAll(r'\', '/')}
  zorphy_annotation: ^3.0.0-dev.8
dev_dependencies:
  build_runner: ^2.17.1
dependency_overrides:
  # Resolve the annotation from the sibling working copy so the scaffold's
  # generated code (which may reference symbols added on master but not yet
  # published, e.g. ZorphyWireMode) analyzes against the in-repo source. `pub`
  # ignores this file for published consumers; the release gate proves the
  # published constraints separately. Mirrors zorphy/pubspec_overrides.yaml.
  zorphy_annotation:
    path: $annotationPath
''');
    expectSuccess(
      await runDart(['pub', 'get'], workingDirectory: fixture.path),
      'fixture dart pub get',
    );
    cliKernel = p.join(fixture.path, 'zorphy_cli.dill');
    mcpKernel = p.join(fixture.path, 'zorphy_mcp_server.dill');

    // Compile BOTH kernels here, not in the first test, so each test works
    // independently under name-filtered execution: `setUpAll` assigns the
    // paths above, then produces the files, so a run that selects only the
    // scaffold/build/analyze test still finds a real kernel.
    final compiles = await Future.wait([
      runDart([
        'compile',
        'kernel',
        p.join(packageRoot.path, 'bin', 'zorphy_cli.dart'),
        '-o',
        cliKernel,
      ], workingDirectory: packageRoot.path),
      runDart([
        'compile',
        'kernel',
        p.join(packageRoot.path, 'bin', 'zorphy_mcp_server.dart'),
        '-o',
        mcpKernel,
      ], workingDirectory: packageRoot.path),
    ]);
    expectSuccess(compiles[0], 'CLI kernel compile');
    expectSuccess(compiles[1], 'MCP kernel compile');
  });

  tearDownAll(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  });

  test('create exposes v3 archetype inputs and no deleted v2 flags', () async {
    final help = await runCli([
      'create',
      '--help',
    ], workingDirectory: packageRoot.path);
    expectSuccess(help, 'zorphy create --help');
    final text = '${help.stdout}\n${help.stderr}';
    expect(text, contains('--archetype'));
    expect(text, contains('--principal-key'));
    expect(text, contains('--variant'));
    for (final removed in [
      '--json',
      '--copywith-fn',
      '--compare',
      '--sealed',
      '--non-sealed',
    ]) {
      expect(text, isNot(contains(removed)));
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'create and add-field keep generic types intact across --field commas',
    () async {
      final dir = p.join(fixture.path, 'lib', 'src', 'domain', 'entities');
      expectSuccess(
        await runCli([
          'create',
          '-n',
          'GenericHolder',
          '--archetype',
          'entity',
          '--principal-key',
          'id',
          '--field',
          'id:String',
          '--field',
          'metadata:Map<String, Object?>',
          '--field',
          'matrix:Map<String, Map<String, List<int?>>>',
          '-o',
          dir,
        ], workingDirectory: fixture.path),
        'zorphy create --field generic',
      );

      final entity = File(p.join(dir, 'generic_holder', 'generic_holder.dart'));
      final source = entity.readAsStringSync();
      expect(source, contains('Map<String, Object?> get metadata;'));
      expect(
        source,
        contains('Map<String, Map<String, List<int?>>> get matrix;'),
      );

      expectSuccess(
        await runCli([
          'add-field',
          '-n',
          'GenericHolder',
          '--field',
          'payload:Map<String, Object?>',
          '-o',
          dir,
        ], workingDirectory: fixture.path),
        'zorphy add-field --field generic',
      );
      expect(
        entity.readAsStringSync(),
        contains('Map<String, Object?> get payload;'),
      );

      expectSuccess(
        await runCli([
          'add-field',
          '-n',
          'GenericHolder',
          '--field',
          'label:String,count:int',
          '-o',
          dir,
        ], workingDirectory: fixture.path),
        'zorphy add-field --field comma list',
      );
      final updated = entity.readAsStringSync();
      expect(updated, contains('String get label;'));
      expect(updated, contains('int get count;'));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'CLI and MCP scaffold v3 source that builds and analyzes cleanly',
    () async {
      for (final command in [
        [
          'create',
          '-n',
          'Product',
          '--archetype',
          'entity',
          '--principal-key',
          'id',
          '--field',
          'title:String',
          '-o',
          entitiesDir,
        ],
        [
          'create',
          '-n',
          'Address',
          '--archetype',
          'value',
          '--field',
          'street:String',
          '-o',
          entitiesDir,
        ],
        [
          'create',
          '-n',
          'PaymentMethod',
          '--archetype',
          'union',
          '--variant',
          'CreditCard:cardNumber:String',
          '-o',
          entitiesDir,
        ],
      ]) {
        expectSuccess(
          await runCli(command, workingDirectory: fixture.path),
          'zorphy ${command.join(' ')}',
        );
      }

      final product = File(p.join(entitiesDir, 'product', 'product.dart'))
          .readAsStringSync();
      final address = File(p.join(entitiesDir, 'address', 'address.dart'))
          .readAsStringSync();
      final paymentMethod = File(
        p.join(entitiesDir, 'payment_method', 'payment_method.dart'),
      ).readAsStringSync();

      for (final source in [product, address, paymentMethod]) {
        expect(source, contains("part '"));
        expect(source, contains(".zorphy.dart';"));
        expect(source, isNot(contains('.g.dart')));
        expect(source, isNot(contains('@Zorphy(')));
        expect(source, isNot(contains(r'$$')));
      }
      expect(product, contains('@ZorphyEntity(principalKey: #id)'));
      expect(product, contains(r'abstract class $Product'));
      expect(address, contains('@ZorphyValue()'));
      expect(paymentMethod, contains('@ZorphyUnion()'));
      expect(paymentMethod, contains(r'class $CreditCard'));
      expect(paymentMethod, contains('cardNumber'));

      final listed = await runCli([
        'list',
        '-o',
        entitiesDir,
      ], workingDirectory: fixture.path);
      expectSuccess(listed, 'zorphy list');
      expect('${listed.stdout}\n${listed.stderr}', contains('Product'));
      expect('${listed.stdout}\n${listed.stderr}', contains('ZorphyEntity'));
      expect('${listed.stdout}\n${listed.stderr}', contains('PaymentMethod'));
      expect('${listed.stdout}\n${listed.stderr}', contains('ZorphyUnion'));

      final legacy = File(p.join(fixture.path, 'tool', 'legacy.dart'));
      await legacy.parent.create(recursive: true);
      legacy.writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'legacy.zorphy.dart';

@Zorphy(generateJson: true)
abstract class \$Legacy {
  String get id;
}
''');

      final mcp = await _McpClient.start(
        executable: Platform.resolvedExecutable,
        script: mcpKernel,
        packageConfig: packageConfig,
        workingDirectory: fixture.path,
      );
      addTearDown(mcp.close);

      final tools = await mcp.call('tools/list', const {});
      final toolsResult = tools['result'] as Map<String, dynamic>;
      final descriptors = (toolsResult['tools'] as List)
          .cast<Map<String, dynamic>>();
      final create = descriptors.singleWhere(
        (tool) => tool['name'] == 'create_entity',
      );
      final schema =
          (create['inputSchema'] as Map<String, dynamic>)['properties']
              as Map<String, dynamic>;
      expect(
        (schema['archetype'] as Map)['enum'],
        containsAll(['entity', 'value', 'union']),
      );
      expect(schema, contains('principalKey'));
      expect(schema, contains('fields'));
      expect(schema, contains('variants'));
      for (final removed in [
        'generateJson',
        'generateCompareTo',
        'sealed',
        'nonSealed',
      ]) {
        expect(schema, isNot(contains(removed)));
      }
      expect(descriptors.map((tool) => tool['name']), contains('migrate_v3'));

      final created = await mcp.call('tools/call', {
        'name': 'create_entity',
        'arguments': {
          'name': 'McpProduct',
          'archetype': 'entity',
          'principalKey': 'id',
          'fields': [
            {'name': 'title', 'type': 'String'},
          ],
        },
      });
      final createdResult = created['result'] as Map<String, dynamic>;
      expect(createdResult['isError'], isNot(true));

      final mcpList = await mcp.call('tools/call', {
        'name': 'list_entities',
        'arguments': <String, dynamic>{},
      });
      final listResult = mcpList['result'] as Map<String, dynamic>;
      expect('${listResult['content']}', contains('McpProduct'));
      expect('${listResult['content']}', contains('ZorphyEntity'));

      final migrated = await mcp.call('tools/call', {
        'name': 'migrate_v3',
        'arguments': {'path': legacy.path, 'apply': true},
      });
      final migratedResult = migrated['result'] as Map<String, dynamic>;
      expect(
        migratedResult['isError'],
        isNot(true),
        reason: '${migratedResult['content']}',
      );
      final migratedSource = legacy.readAsStringSync();
      expect(migratedSource, contains('@ZorphyEntity(principalKey: #id)'));
      expect(migratedSource, isNot(contains('@Zorphy(')));
      // #538: the mandatory v3 part directive survives migration.
      expect(migratedSource, contains("part 'legacy.zorphy.dart';"));

      expectSuccess(
        await runDart([
          'run',
          'build_runner',
          'build',
          '--delete-conflicting-outputs',
        ], workingDirectory: fixture.path),
        'fixture build_runner build',
      );
      for (final name in [
        'product/product',
        'address/address',
        'payment_method/payment_method',
        'mcp_product/mcp_product',
      ]) {
        expect(
          File(p.join(entitiesDir, '$name.zorphy.dart')).existsSync(),
          isTrue,
          reason: 'missing generated v3 part for $name',
        );
      }

      final analysis = await runDart([
        'analyze',
        '--fatal-infos',
      ], workingDirectory: fixture.path);
      expectSuccess(analysis, 'fixture dart analyze --fatal-infos');
    },
    // Cold e2e: fresh fixture runs pub get + scaffold + build_runner build +
    // analyze --fatal-infos + an MCP subprocess. 3 min was too tight under
    // host load (measured ~2m40s cold alone, >3 min concurrent); 10 min
    // keeps headroom while still failing a genuine hang.
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

class _McpClient {
  _McpClient(this._process, this._responses);

  final Process _process;
  final StreamIterator<String> _responses;
  int _nextId = 1;

  static Future<_McpClient> start({
    required String executable,
    required String script,
    required String packageConfig,
    required String workingDirectory,
  }) async {
    final process = await Process.start(executable, [
      '--packages=$packageConfig',
      script,
    ], workingDirectory: workingDirectory);
    process.stderr.transform(utf8.decoder).listen((_) {});
    return _McpClient(
      process,
      StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      ),
    );
  }

  Future<Map<String, dynamic>> call(
    String method,
    Map<String, dynamic> params,
  ) async {
    final id = _nextId++;
    _process.stdin.writeln(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }),
    );
    while (await _responses.moveNext().timeout(const Duration(seconds: 30))) {
      final response = jsonDecode(_responses.current) as Map<String, dynamic>;
      if (response['id'] == id) return response;
    }
    throw StateError('MCP server closed before responding to $method');
  }

  Future<void> close() async {
    await _process.stdin.close();
    await _process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        _process.kill();
        return -1;
      },
    );
    await _responses.cancel();
  }
}
