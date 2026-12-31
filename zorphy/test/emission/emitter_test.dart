// Paired test for zorphy/lib/src/emission/emitter.dart (§3.9). ZorphyEmitter
// is the code_builder -> formatted-Dart pipeline. Its emit/emitSpecs are
// deterministic and honor the page width; emitting a trivial class and
// checking stable, formatted output pins the pipeline entry point without
// depending on statement-level code_builder details.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emitter.dart';

Library buildLib() => Library(
  (b) => b.body.add(
    Class(
      (c) => c
        ..name = 'Foo'
        ..fields.addAll([
          Field(
            (f) => f
              ..name = 'x'
              ..type = refer('int'),
          ),
        ]),
    ),
  ),
);

void main() {
  group('ZorphyEmitter', () {
    test('emits a trivial class as formatted, deterministic Dart', () {
      final out = ZorphyEmitter().emit(buildLib());
      expect(out, contains('class Foo'));
      expect(out, contains('int'));
      // deterministic: same input, same output
      expect(ZorphyEmitter().emit(buildLib()), out);
      expect(out, contains('{'));
    });

    test('emitStrict agrees with emit for a plain library', () {
      expect(
        ZorphyEmitter().emitStrict(buildLib()),
        ZorphyEmitter().emit(buildLib()),
      );
    });

    test('a custom page width is accepted and still emits', () {
      expect(
        () => ZorphyEmitter.withPageWidth(40).emit(buildLib()),
        returnsNormally,
      );
    });
  });
}
