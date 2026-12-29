// Self-contained file-scanning and header-trivia helpers extracted from MigratorCli.
///
// Part of cli.dart; see the facade for [MigratorCli] and its [run] entry point.
part of '../cli.dart';

/// Static helpers pulled out of [MigratorCli] to respect the module LOC
/// ceiling; they depend only on the cli's static constants and their args.
class _MigratorCliInternal {
  static List<String> _collectDartFiles(String target) {
    final entity = FileSystemEntity.typeSync(target);
    final files = <String>[];

    bool skip(File file) =>
        MigratorCli._generatedFilePattern.hasMatch(file.path) ||
        file.path
            .split(Platform.pathSeparator)
            .any((seg) => seg.startsWith('.') || seg == 'build');

    if (entity == FileSystemEntityType.file) {
      final f = File(target);
      if (f.path.endsWith('.dart') && !skip(f)) files.add(f.absolute.path);
    } else if (entity == FileSystemEntityType.directory) {
      // One explicit walk covers a package root's `test/` and
      // `integration_test/` too: adding them as extra roots only produced
      // duplicates the final `toSet()` removed.
      //
      // `followLinks: false` is deliberate: with links followed, a symlink
      // cycle duplicates the whole tree and a link out of the target root
      // scans (and later rewrites) files the caller never named. A pruned
      // directory is skipped before it is descended into, not filtered after
      // its files were already walked.
      final pending = <Directory>[Directory(target)];
      while (pending.isNotEmpty) {
        final dir = pending.removeLast();
        final List<FileSystemEntity> entries;
        try {
          entries = dir.listSync(followLinks: false);
        } on FileSystemException {
          // An unreadable directory is skipped, not fatal: the files found
          // elsewhere are still worth scanning.
          continue;
        }
        for (final e in entries) {
          if (e is Directory) {
            if (MigratorCli._prunedDirectories.contains(p.basename(e.path)))
              continue;
            pending.add(e);
          } else if (e is File && e.path.endsWith('.dart') && !skip(e)) {
            files.add(e.absolute.path);
          }
          // A Link is left alone on purpose: following it is exactly how a
          // cycle or an out-of-tree scan happens.
        }
      }
    }
    // Shared parts (zorphy 3.0's `lib/_br_/<name>.part.dart`) are generated
    // code too, but no extension rule catches them — and scanning them makes
    // every class look used, because a generated part names all of them.
    // A file that cannot even be read is left in the scan: dropping it would
    // silently shrink the evidence `lean` decides on, and the read below
    // then fails inside the caller's handled `Analysis error:` path instead
    // of throwing from here, before anything has been printed.
    files.removeWhere((file) {
      if (file.split(Platform.pathSeparator).contains('_br_')) return true;
      final String head;
      try {
        head = _MigratorCliInternal._readHeader(file);
      } on FileSystemException {
        return false;
      }
      return MigratorCli._partOfPattern.hasMatch(
        _MigratorCliInternal._stripLeadingTrivia(head),
      );
    });
    return files.toSet().toList()..sort();
  }

  /// Reads at most [MigratorCli._headerProbeBytes] from the start of [path].
  static String _readHeader(String path) {
    final raf = File(path).openSync();
    try {
      final bytes = raf.readSync(MigratorCli._headerProbeBytes);
      // The cap can cut a multi-byte character in half: malformed trailing
      // bytes are expected and must not turn into an exception.
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      raf.closeSync();
    }
  }

  /// Drops leading whitespace and comments (line, doc, and nested block) so a
  /// license header or a `// @dart=` line cannot hide the first directive.
  ///
  /// Returns the empty string when the cap cut the header inside trivia: the
  /// caller then keeps the file, the conservative direction.
  static String _stripLeadingTrivia(String source) {
    var i = 0;
    while (i < source.length) {
      if (source.startsWith('//', i)) {
        final newline = source.indexOf('\n', i);
        if (newline < 0) return '';
        i = newline + 1;
      } else if (source.startsWith('/*', i)) {
        var depth = 1;
        i += 2;
        while (i < source.length && depth > 0) {
          if (source.startsWith('/*', i)) {
            depth++;
            i += 2;
          } else if (source.startsWith('*/', i)) {
            depth--;
            i += 2;
          } else {
            i++;
          }
        }
        if (depth > 0) return '';
      } else if (_MigratorCliInternal._isWhitespace(source.codeUnitAt(i))) {
        i++;
      } else {
        break;
      }
    }
    return source.substring(i);
  }

  static bool _isWhitespace(int codeUnit) =>
      codeUnit == 0x20 || // space
      codeUnit == 0x09 || // tab
      codeUnit == 0x0A || // line feed
      codeUnit == 0x0D; // carriage return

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
