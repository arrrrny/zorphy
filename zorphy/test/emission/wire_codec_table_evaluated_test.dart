// Runtime-tagged coverage for the generated wire codec tables
// (arrrrny/zorphy#1187): the composed part is asserted in-process against the
// real analyzer-resolved fixture.
//
// The spawned end-to-end run lives beside it in the proof layer
// (`test/emission/wire_codec_table_runtime_test.dart`): the fast mutation
// scope must stay process-spawn free (issue #392), and a `dart run` is exactly
// the spawn the scope guard refuses. Both halves sit outside the sweep, which
// runs only the manifest's `test/runtime` command; the `analyzer` tag does not
// include this file.
//
// The table's round trip has to hold against the real generated
// `toWire()`/`fromWire()` pair, and an unknown type name has to fail closed to
// `null` at runtime, not throw. This half pins the composed source; its
// proof-layer twin executes it.

@Timeout(Duration(minutes: 3))
@Tags(['analyzer'])
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';

import '../support/wire_codec_table_fixture.dart';

/// Every fixture is written under here; one `tearDownAll` removes it.
final _tmpRoot = Directory('test/.wire_codec_runtime_tmp');

void main() {
  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('the composed part carries the family tables', () async {
    final ir = await resolveWireCodecTableFixture(_tmpRoot);
    final part = const ArchetypeComposer().compose(ir);

    // The composer is the production seam: the table has to be in its output.
    expect(part, contains('final class CartIntentWireCodecs'));
    expect(part, contains('final class PaymentStatusWireCodecs'));
  });
}
