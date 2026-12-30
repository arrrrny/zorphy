import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart' as mcp;

/// The paired suite for `lib/src/mcp/zorphy_mcp_server/entity_tools.dart`
/// (AGENTS.md rule 9): the workspace confinement every filesystem tool
/// argument goes through, and the escape shapes it must refuse.
/// MCP tool-call harness: drives one `tools/call` through the server's `main`
/// over scripted stdin/stdout (isolate-local), the pattern the other MCP
/// suites use.
Future<Map<String, Object?>> _callTool(
  String tool,
  Map<String, Object?> arguments,
) async {
  final stdin = _ScriptedStdin([
    '{"jsonrpc":"2.0","id":1,"method":"initialize"}',
    '{"jsonrpc":"2.0","method":"notifications/initialized"}',
    '{"jsonrpc":"2.0","id":2,"method":"tools/call",'
        '"params":{"name":"$tool","arguments":'
        '${jsonEncode(arguments)}}}',
  ]);
  final out = _CapturedStdout();
  final err = _CapturedStdout();
  await IOOverrides.runZoned(
    () => mcp.main(const <String>[]),
    stdin: () => stdin,
    stdout: () => out,
    stderr: () => err,
  );
  await out.close();
  await err.close();
  final lines = const LineSplitter()
      .convert(out.text)
      .where((l) => l.isNotEmpty)
      .toList();
  for (final line in lines.reversed) {
    final decoded = jsonDecode(line) as Map<String, Object?>;
    if (decoded['id'] == 2) return decoded;
  }
  fail('no tools/call response for $tool; stdout: ${out.text} stderr: ${err.text}');
}

bool _isError(Map<String, Object?> response) {
  final result = response['result'];
  return result is Map && result['isError'] == true;
}

String _text(Map<String, Object?> response) {
  final result = response['result'];
  if (result is Map) {
    final content = result['content'];
    if (content is List && content.isNotEmpty) {
      final first = content.first;
      if (first is Map && first['text'] is String) {
        return first['text'] as String;
      }
    }
  }
  if (response['error'] is Map) return 'error: ${response['error']}';
  return response.toString();
}

/// A [Stdin] over a fixed script of lines, installed through [IOOverrides].
class _ScriptedStdin extends Stream<List<int>> implements Stdin {
  _ScriptedStdin(Iterable<String> lines)
    : _source = Stream<List<int>>.multi((controller) {
        for (final line in lines) {
          controller.add(utf8.encode('$line\n'));
        }
        unawaited(controller.close());
      });

  final Stream<List<int>> _source;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _source.listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  int readByteSync() => throw UnsupportedError('readByteSync');

  @override
  String? readLineSync({
    Encoding encoding = systemEncoding,
    bool retainNewlines = false,
  }) => throw UnsupportedError('readLineSync');

  @override
  bool get echoMode => true;
  @override
  set echoMode(bool echoMode) {}
  @override
  bool get echoNewlineMode => true;
  @override
  set echoNewlineMode(bool echoNewlineMode) {}
  @override
  bool get lineMode => true;
  @override
  set lineMode(bool lineMode) {}
  @override
  bool get hasTerminal => false;
  @override
  bool get supportsAnsiEscapes => false;
}

/// A [Stdout] that keeps what was written, installed through [IOOverrides].
class _CapturedStdout implements Stdout {
  final StringBuffer _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  Encoding encoding = utf8;

  @override
  String lineTerminator = '\n';

  @override
  bool get hasTerminal => false;

  @override
  int get terminalColumns => 80;

  @override
  int get terminalLines => 24;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  IOSink get nonBlocking => this;

  @override
  void add(List<int> data) => _buffer.write(utf8.decode(data));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> get done async {}

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _buffer.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _buffer.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);
}

void main() {
  late Directory root;
  late Directory outside;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('zorphy_confine_');
    outside = await Directory.systemTemp.createTemp('zorphy_outside_');
  });

  tearDown(() async {
    await root.delete(recursive: true);
    await outside.delete(recursive: true);
  });

  String canonical(String path) => Directory(path).resolveSymbolicLinksSync();

  test('a relative path resolves under the workspace root', () {
    expect(
      confineWorkspacePath(
        'lib/entities',
        argument: 'outputDir',
        workspaceRoot: root.path,
      ),
      p.join(canonical(root.path), 'lib', 'entities'),
    );
  });

  test('the workspace root itself is accepted', () {
    expect(
      confineWorkspacePath(
        '.',
        argument: 'directory',
        workspaceRoot: root.path,
      ),
      canonical(root.path),
    );
  });

  test('lexical traversal is rejected', () {
    expect(
      () => confineWorkspacePath(
        '../escape',
        argument: 'outputDir',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('an absolute path outside the workspace is rejected', () {
    expect(
      () => confineWorkspacePath(
        outside.path,
        argument: 'path',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('a symlinked directory pointing outside is rejected', () {
    Link(p.join(root.path, 'escape')).createSync(outside.path);
    expect(
      () => confineWorkspacePath(
        'escape/entities',
        argument: 'outputDir',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('a new file under a symlinked parent is rejected before creation', () {
    Link(p.join(root.path, 'escape')).createSync(outside.path);
    final target = p.join(outside.path, 'new', 'file.dart');
    expect(
      () => confineWorkspacePath(
        'escape/new/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
    expect(File(target).existsSync(), isFalse);
    expect(Directory(p.dirname(target)).existsSync(), isFalse);
  });

  test('a symlink that stays inside the workspace is accepted', () {
    Directory(p.join(root.path, 'real')).createSync();
    Link(p.join(root.path, 'inside')).createSync(p.join(root.path, 'real'));
    expect(
      confineWorkspacePath(
        'inside/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      p.join(canonical(root.path), 'real', 'file.dart'),
    );
  });

  test('a dangling symlink is followed to its outside target', () {
    // The link's name does not exist yet, but its written target is outside:
    // once that target is created, a write through the link would escape.
    Link(p.join(root.path, 'dangling'))
        .createSync(p.join(outside.path, 'missing'));
    expect(
      () => confineWorkspacePath(
        'dangling/sub/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('a dangling symlink pointing inside is accepted', () {
    Link(p.join(root.path, 'dangling'))
        .createSync(p.join(root.path, 'missing'));
    expect(
      confineWorkspacePath(
        'dangling/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      p.join(canonical(root.path), 'missing', 'file.dart'),
    );
  });

  test(
    'an absolute path through a symlinked alias of the root is accepted',
    () {
      // Lexically the alias path is outside the root, but it names the
      // workspace through a link: the physical target is inside.
      Link(p.join(outside.path, 'ws-alias')).createSync(canonical(root.path));
      expect(
        confineWorkspacePath(
          p.join(outside.path, 'ws-alias', 'lib', 'x.dart'),
          argument: 'path',
          workspaceRoot: root.path,
        ),
        p.join(canonical(root.path), 'lib', 'x.dart'),
      );
    },
  );

  test('a non-string or empty value is invalid params, not a cast error', () {
    for (final value in <Object?>[42, '', null, <String, Object?>{}]) {
      expect(
        () => confineWorkspacePath(
          value,
          argument: 'path',
          workspaceRoot: root.path,
        ),
        throwsA(predicate((error) => '$error'.contains('Invalid params'))),
        reason: '$value',
      );
    }
  });

  group('issue #1558 — MCP create_entity confines derived subtype paths', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_1558_mcp_');
      mcp.workspaceRootOverride = workdir.path;
      Directory('${workdir.path}/out/entities').createSync(recursive: true);
    });

    tearDown(() async {
      mcp.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test('a subtype escaping the workspace is confined, not written outside', () async {
      final response = await _callTool('create_entity', {
        'name': 'Parent',
        'archetype': 'entity',
        'outputDir': '${workdir.path}/out/entities',
        'fields': [
          {'name': 'id', 'type': 'String'},
        ],
        'subtypes': ['../../../../escape_sub'],
        'generateSubtypes': true,
      });
      // The derived subtype target is confined to the workspace root: the tool
      // must reject it with a confinement error before any write.
      expect(_isError(response), isTrue, reason: _text(response));
      expect(
        _text(response),
        contains('outside the workspace root'),
        reason: _text(response),
      );
    });
  });
}
