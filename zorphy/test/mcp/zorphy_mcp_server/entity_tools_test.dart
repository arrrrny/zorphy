import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart';

/// The paired suite for `lib/src/mcp/zorphy_mcp_server/entity_tools.dart`
/// (AGENTS.md rule 9): the workspace confinement every filesystem tool
/// argument goes through, and the escape shapes it must refuse.
void main() {
  late Directory root;
  late Directory outside;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('zorphy_confine_');
    outside = await Directory.systemTemp.createTemp('zorphy_outside_');
  });

  tearDown(() async {
    await root.delete(recursive: true);
    await outside.delete(recursive: true);
  });

  String canonical(String path) => Directory(path).resolveSymbolicLinksSync();

  test('a relative path resolves under the workspace root', () {
    expect(
      confineWorkspacePath(
        'lib/entities',
        argument: 'outputDir',
        workspaceRoot: root.path,
      ),
      p.join(canonical(root.path), 'lib', 'entities'),
    );
  });

  test('the workspace root itself is accepted', () {
    expect(
      confineWorkspacePath(
        '.',
        argument: 'directory',
        workspaceRoot: root.path,
      ),
      canonical(root.path),
    );
  });

  test('lexical traversal is rejected', () {
    expect(
      () => confineWorkspacePath(
        '../escape',
        argument: 'outputDir',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('an absolute path outside the workspace is rejected', () {
    expect(
      () => confineWorkspacePath(
        outside.path,
        argument: 'path',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('a symlinked directory pointing outside is rejected', () {
    Link(p.join(root.path, 'escape')).createSync(outside.path);
    expect(
      () => confineWorkspacePath(
        'escape/entities',
        argument: 'outputDir',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('a new file under a symlinked parent is rejected before creation', () {
    Link(p.join(root.path, 'escape')).createSync(outside.path);
    final target = p.join(outside.path, 'new', 'file.dart');
    expect(
      () => confineWorkspacePath(
        'escape/new/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
    expect(File(target).existsSync(), isFalse);
    expect(Directory(p.dirname(target)).existsSync(), isFalse);
  });

  test('a symlink that stays inside the workspace is accepted', () {
    Directory(p.join(root.path, 'real')).createSync();
    Link(p.join(root.path, 'inside')).createSync(p.join(root.path, 'real'));
    expect(
      confineWorkspacePath(
        'inside/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      p.join(canonical(root.path), 'real', 'file.dart'),
    );
  });

  test('a dangling symlink is followed to its outside target', () {
    // The link's name does not exist yet, but its written target is outside:
    // once that target is created, a write through the link would escape.
    Link(p.join(root.path, 'dangling'))
        .createSync(p.join(outside.path, 'missing'));
    expect(
      () => confineWorkspacePath(
        'dangling/sub/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      throwsArgumentError,
    );
  });

  test('a dangling symlink pointing inside is accepted', () {
    Link(p.join(root.path, 'dangling'))
        .createSync(p.join(root.path, 'missing'));
    expect(
      confineWorkspacePath(
        'dangling/file.dart',
        argument: 'path',
        workspaceRoot: root.path,
      ),
      p.join(canonical(root.path), 'missing', 'file.dart'),
    );
  });

  test(
    'an absolute path through a symlinked alias of the root is accepted',
    () {
      // Lexically the alias path is outside the root, but it names the
      // workspace through a link: the physical target is inside.
      Link(p.join(outside.path, 'ws-alias')).createSync(canonical(root.path));
      expect(
        confineWorkspacePath(
          p.join(outside.path, 'ws-alias', 'lib', 'x.dart'),
          argument: 'path',
          workspaceRoot: root.path,
        ),
        p.join(canonical(root.path), 'lib', 'x.dart'),
      );
    },
  );

  test('a non-string or empty value is invalid params, not a cast error', () {
    for (final value in <Object?>[42, '', null, <String, Object?>{}]) {
      expect(
        () => confineWorkspacePath(
          value,
          argument: 'path',
          workspaceRoot: root.path,
        ),
        throwsA(predicate((error) => '$error'.contains('Invalid params'))),
        reason: '$value',
      );
    }
  });
}
