import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart';

/// An error whose text is exactly [text], so a runtime prefix can be fed
/// without a real class that carries it.
class _TextError implements Exception {
  const _TextError(this.text);

  final String text;

  @override
  String toString() => text;
}

void main() {
  group('toolErrorResult', () {
    test('names the problem without the class that carried it', () {
      for (final error in <Object>[
        StateError('boom'), // Bad state: boom
        Exception('boom'), // Exception: boom
        ArgumentError('boom'), // Invalid argument(s): boom
        const _TextError('StateError: boom'),
        const _TextError('ArgumentError: boom'),
      ]) {
        final result = toolErrorResult(error);
        expect(result['isError'], isTrue, reason: '$error');
        expect(result['content'], [
          {'type': 'text', 'text': 'Error: boom'},
        ], reason: '$error');
      }
    });

    test('leaves a message that carries no runtime prefix alone', () {
      final result = toolErrorResult(const _TextError('boom'));
      expect(result['isError'], isTrue);
      expect(result['content'], [
        {'type': 'text', 'text': 'Error: boom'},
      ]);
    });

    test('a path-confinement rejection keeps its message', () {
      final result = toolErrorResult(
        ArgumentError('"outputDir" is outside the workspace root: ../escape'),
      );
      expect(result['isError'], isTrue);
      expect(result['content'], [
        {
          'type': 'text',
          'text': 'Error: "outputDir" is outside the workspace root: ../escape',
        },
      ]);
    });
  });
}
