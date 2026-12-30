// Regression for #1602: the shared-part harness must clean the fixture
// directory it creates even when the test body throws, so a failing test can
// never leak `test/.shared_part_*_tmp/fixture_*` into the working tree.
//
// Red before the fix: [makeSharedPartFixtureDir] registered no teardown, so
// the assertion below (registered first, hence running last — teardowns run
// LIFO) observed the fixture still on disk and this test failed. After the
// fix the harness's own teardown runs first and removes the directory.

import 'dart:io';

import 'package:test/test.dart';

import 'shared_part_builder_harness.dart';

void main() {
  test(
    'harness fixture dir is deleted even when the test body throws',
    () {
      Directory? fixture;

      // Registered FIRST so it runs LAST (teardowns run LIFO): it observes the
      // directory after the harness's own teardown has had its turn. Before the
      // fix nothing else cleans it, so this assertion sees the leak and fails.
      addTearDown(() {
        expect(
          fixture == null || !fixture!.existsSync(),
          isTrue,
          reason: 'shared_part_builder_harness leaked its temp fixture dir',
        );
      });

      final created = makeSharedPartFixtureDir('test/.shared_part_cleanup_tmp');
      fixture = created;
      expect(created.existsSync(), isTrue);

      // The body "throws" — caught so the suite stays green, but the throw is
      // real and happens while the fixture is live; the harness teardown must
      // still fire and remove it when the test ends.
      expect(
        () => throw StateError('intentional body failure'),
        throwsStateError,
      );
    },
  );
}