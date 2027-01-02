/// The `zorphy` package version, in the one place a tool reads it.
///
/// `pubspec.yaml` is what pub publishes and what a lockfile resolves, but a CLI
/// banner cannot read it at runtime — the package's own root is not a path it
/// can rely on once it is activated into `~/.pub-cache`. So the constant lives
/// here and `test/version_test.dart` pins it to the pubspec, which is what makes
/// a version bump that forgets this file fail instead of shipping a banner that
/// lies (`zorphy --version` answered `3.0.0` while the package was `3.3.6`).
library;

const String packageVersion = '3.11.10';
