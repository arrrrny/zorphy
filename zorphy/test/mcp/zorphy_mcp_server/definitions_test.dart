// Paired suite for `lib/src/mcp/zorphy_mcp_server/definitions.dart`
// (AGENTS.md rule 9): the field/variant decoders and the validation they run
// before any creation. Each test pins one behaviour the fast MCP suites leave
// open, so the mutation sweep grades this file rather than the slow contract
// test for these lines.
//
// The decoder functions are `@visibleForTesting` and called directly. The
// validation helpers (`_fieldDefinitions` / `_variantDefinitions`) are private
// to the part, so they are exercised through the `create_entity` tool over the
// in-process stdio loop (same shape as
// `zorphy_mcp_server_in_process_test.dart`).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart' as server;

void main() {
  group('fieldDefinitions / decodeField', () {
    test('a null field list decodes to an empty list (no cast on null)', () {
      // L16: `if (rawFields == null) return const [];` — a null must short
      // circuit to [] instead of falling through to a null-as-List cast.
      expect(server.fieldDefinitions(null), isEmpty);
    });

    test('a nullable type keeps the name and strips the trailing "?"', () {
      // L33: `rawType.substring(0, rawType.length - 1)` — the "?" must be
      // dropped by one character, leaving the bare type and setting nullable.
      final field = server.decodeField({'name': 'note', 'type': 'String?'});
      expect(field.name, 'note');
      expect(field.type, 'String');
      expect(field.nullable, isTrue);
    });

    test('a non-nullable type is kept verbatim and not flagged nullable', () {
      final field = server.decodeField({'name': 'id', 'type': 'String'});
      expect(field.type, 'String');
      expect(field.nullable, isFalse);
    });

    test('an object-form field preserves the external marker and jsonName', () {
      // The string form parses `url:!WebUri` (external) and
      // `note:String:json=note` (wire name); the object form must carry the
      // same information through decodeField instead of dropping it.
      final field = server.decodeField({
        'name': 'url',
        'type': '!WebUri',
        'jsonName': 'link',
      });
      expect(
        field.isExternal,
        isTrue,
        reason: 'the ! prefix must set isExternal',
      );
      expect(field.type, 'WebUri', reason: 'the ! prefix must be stripped');
      expect(field.jsonName, 'link');
      expect(field.nullable, isFalse);
    });

    test('an object-form field accepts the wireName alias for jsonName', () {
      final field = server.decodeField({
        'name': 'in_',
        'type': 'String',
        'wireName': 'in',
      });
      expect(field.jsonName, 'in');
      expect(field.isExternal, isFalse);
    });
  });

  group('variantDefinitions', () {
    test('a string variant with a name and fields parses', () {
      // L43 (`separator <= 0`): a valid variant (separator > 0) must parse.
      // This kills the "throw for every separator" direction of the guard.
      final variants = server.variantDefinitions(['Circle:radius:double']);
      expect(variants, hasLength(1));
      expect(variants.first.name, 'Circle');
      expect(variants.first.fields, hasLength(1));
      expect(variants.first.fields.single.name, 'radius');
      expect(variants.first.fields.single.type, 'double');
    });

    test('a variant with an empty name (separator at 0) is rejected', () {
      // L43: a separator at index 0 means the name is empty — the guard must
      // throw. This kills the "never throw for separator 0" direction.
      expect(
        () => server.variantDefinitions([':radius:double']),
        throwsArgumentError,
      );
    });

    test('a variant with no colon is rejected as invalid (separator -1)', () {
      // L43: a string with no ':' has separator == -1, which still satisfies
      // `<= 0`, so the guard must throw the "Invalid variant" ArgumentError
      // rather than fall through to a negative substring split (which a
      // `== 0` regression would allow).
      expect(
        () => server.variantDefinitions(['Circle']),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Invalid variant'),
          ),
        ),
      );
    });

    test('an object variant without a "fields" key has no fields', () {
      // `_variantDefinitions` skips a variant whose fields are null (L128);
      // variantDefinitions itself must still build it with an empty field
      // list rather than throwing on the missing key.
      final variants = server.variantDefinitions([
        {'name': 'Empty'},
      ]);
      expect(variants, hasLength(1));
      expect(variants.first.name, 'Empty');
      expect(variants.first.fields, isEmpty);
    });
  });

  group('create_entity validation (private helpers via the tool)', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_defn_');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    test(
      'a malformed object field is invalid params, not a cast error',
      () async {
        // L100: the `_validateFieldMembers` call in `_fieldDefinitions` must
        // run — a non-string "name" is -32602 before any cast. Without the
        // call the decoder would surface a raw cast error instead.
        final response = await _callTool('create_entity', {
          'name': 'Bad',
          'archetype': 'entity',
          'fields': [
            {'name': 123, 'type': 'String'},
          ],
        });
        expect(_isInvalidParams(response), isTrue, reason: _text(response));
        expect(_text(response), contains('string "name"'));
      },
    );

    test('a variant with a malformed field is invalid params', () async {
      // L139: the `_validateFieldMembers` call on
      // `variants[].fields` must run — a non-string "type" inside a variant
      // field is -32602, not a raw cast error.
      final response = await _callTool('create_entity', {
        'name': 'BadUnion',
        'archetype': 'union',
        'variants': [
          {
            'name': 'Broken',
            'fields': [
              {'name': 'x', 'type': 42},
            ],
          },
        ],
      });
      expect(_isInvalidParams(response), isTrue, reason: _text(response));
      expect(_text(response), contains('variants[].fields'));
    });

    test('a union variant with no fields is accepted on a dry run', () async {
      // L128: `if (fields == null) continue;` — a variant object with no
      // "fields" key must be skipped over and accepted, not treated as a
      // non-list and rejected. A dry run writes nothing.
      final response = await _callTool('create_entity', {
        'name': 'Shape',
        'archetype': 'union',
        'dryRun': true,
        'variants': [
          {'name': 'Empty'},
          {
            'name': 'Filled',
            'fields': [
              {'name': 'r', 'type': 'double'},
            ],
          },
        ],
      });
      expect(_isInvalidParams(response), isFalse, reason: _text(response));
      expect(_text(response), contains('union: Shape'));
    });
  });
}

/// Drives one `tools/call` through the server's own `main` over scripted
/// stdin/stdout (isolate-local, so it does not race other suites).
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
    () => server.main(const <String>[]),
    stdin: () => stdin,
    stdout: () => out,
    stderr: () => err,
  );
  await out.close();
  await err.close();
  // The tools/call response is the last line carrying an id of 2.
  final lines = const LineSplitter()
      .convert(out.text)
      .where((l) => l.isNotEmpty)
      .toList();
  for (final line in lines.reversed) {
    final decoded = jsonDecode(line) as Map<String, Object?>;
    if (decoded['id'] == 2) return decoded;
  }
  fail(
    'no tools/call response for $tool; stdout: ${out.text} stderr: ${err.text}',
  );
}

bool _isInvalidParams(Map<String, Object?> response) {
  final error = response['error'];
  return error is Map && error['code'] == -32602;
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
  if (response['error'] is Map) {
    return 'error: ${response['error']}';
  }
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
  }) => _source.listen(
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
