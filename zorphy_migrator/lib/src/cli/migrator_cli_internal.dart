// Self-contained file-scanning and header-trivia helpers extracted from MigratorCli.
//
// Part of cli.dart; see the facade for [MigratorCli] and its [run] entry point.
part of '../cli.dart';

/// Static helpers pulled out of [MigratorCli] to respect the module LOC
/// ceiling; they depend only on the cli's static constants and their args.
class _MigratorCliInternal {
  /// Writes [contents] beside [file] as a temp file and returns the pair a
  /// later rename completes.
  ///
  /// The destination is resolved first: a symlinked target is written through
  /// (the link stays a link) instead of being replaced by the rename. The
  /// original's permission bits are restored on the temp file before the
  /// rename, because a rename swaps the inode and the temp would otherwise
  /// carry `0666 & ~umask` (a `0600` source silently widening to `0644`).
  /// Ownership and ACLs/xattrs cannot be restored without privileges.
  static ({File temp, File target}) _prepareTemp(File file, String contents) {
    final target = File(file.resolveSymbolicLinksSync());
    final originalMode = target.existsSync()
        ? target.statSync().mode & 0xFFF
        : null;
    final temp = File(
      p.join(
        target.parent.path,
        '.${p.basename(target.path)}.$pid.'
        '${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    try {
      temp.writeAsStringSync(contents, flush: true);
      if (originalMode != null && !Platform.isWindows) {
        Process.runSync('chmod', [originalMode.toRadixString(8), temp.path]);
      }
    } on FileSystemException {
      if (temp.existsSync()) {
        try {
          temp.deleteSync();
        } on FileSystemException {
          // Best effort: the original file is untouched either way.
        }
      }
      rethrow;
    }
    return (temp: temp, target: target);
  }
}
