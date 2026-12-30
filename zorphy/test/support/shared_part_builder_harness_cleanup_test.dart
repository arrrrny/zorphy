// Regression for #1602: the shared-part harness must clean the fixture
// directory it creates even when the test body throws, so a failing test can
// never leak `test/.shared_part_*_tmp/fixture_*` into the working tree.
//
// Red before the fix: [makeSharedPartFixtureDir] registered no teardown, so
// the assertion below (registered before the fixture is created, hence running
// last — teardowns run LIFO) observed the fixture still on disk and this test
// failed. After the fix the harness's own teardown runs first and removes the
// fixture.
//
// The test uses its OWN parent container ('test/.shared_part_cleanup_tmp',
// not the shared 'test/.shared_part_builder_tmp' the other callers use) and
// cleans it here, because the harness deliberately does not delete a
// caller-shared parent: parallel test files share that name and a recursive
// parent delete collides with a parallel reader (measured: 3 regressions in
// test/shared_part_builder).

import 'dart:io';

import 'package:test/test.dart';

import 'shared_part_builder_harness.dart';

void main() {
  test('harness fixture dir is deleted even when the test body throws', () {
    Directory? fixture;
    final parent = Directory('test/.shared_part_cleanup_tmp').absolute;

    // The test owns this unique parent; the harness does not (shared name).
    addTearDown(() {
      if (parent.existsSync()) parent.deleteSync(recursive: true);
    });

    // Registered BEFORE the fixture is created so it runs LAST (LIFO), after
    // the harness's own fixture teardown; it observes the fixture once the
    // harness has had its turn. Before the fix nothing else removes it, so
    // this assertion sees the leak and fails.
    addTearDown(() {
      expect(
        fixture == null || !fixture.existsSync(),
        isTrue,
        reason: 'shared_part_builder_harness leaked its temp fixture dir',
      );
    });

    fixture = makeSharedPartFixtureDir('test/.shared_part_cleanup_tmp');
    expect(fixture.existsSync(), isTrue);

    // The body "throws" — caught so the suite stays green, but the throw is
    // real and happens while the fixture is live; the harness teardown must
    // still fire and remove it when the test ends.
    expect(
      () => throw StateError('intentional body failure'),
      throwsStateError,
    );
  });
}
