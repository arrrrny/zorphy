import 'package:path/path.dart' as p;

/// An absolute path that no `pubspec.yaml` claims, rooted at a directory that
/// is never created.
///
/// The ambient temp dir is not usable for this: a forklift lane runs with
/// `TMPDIR=/var/tmp/lane-task-<id>/tmp`, and shared scratch can hold a stray
/// `pubspec.yaml` (one sat in `/var/tmp` when zorphy#1245 was filed). The
/// package-root probe in `EntityCreator.packageRelativeOutputDir` walks every
/// ancestor, so a temp fixture under such scratch resolves against the stray
/// package instead of reaching the no-package fallback. Nothing exists under
/// this root, so the whole ancestor chain is pubspec-free by construction.
String unclaimedPath(String tail) =>
    p.posix.join('/', 'zorphy-unclaimed-fixture', tail);
