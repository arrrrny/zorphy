import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';

/// Regression for arrrrny/zorphy#1595: `removeField` reuses the single parse
/// of the target file and reports the remaining getters as the target class's
/// getters minus the removed member. These tests pin the RESULT of that reuse
/// — the exact remaining field list and the rewritten file — so a reintroduced
/// second parse that drifts, or a filter that removes/keeps the wrong member,
/// fails here.
///
/// The parse-count itself is a performance property, not a behavior: the reuse
/// is output-identical to the re-parse it replaces, so no behavioral test can
/// fail on the unfixed tree. The "computed once" half of the issue is covered
/// by the line-scoped mutation evidence recorded in the cycle log; the cache in
/// `json_pointer_emitter_internal.dart` is guarded by
/// `test/emission/json_pointer_emitter_internal_test.dart`.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_ec_reuse_');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  String entitySrc(String className, String members) =>
      'abstract class \$$className {\n$members\n}\n';

  String writeEntity(String className, String body) {
    final snake = className[0].toLowerCase() + className.substring(1);
    final dir = Directory('${tmp.path}/lib/src/domain/entities/$snake');
    dir.createSync(recursive: true);
    final file = File('${dir.path}/$snake.dart');
    file.writeAsStringSync(body);
    return file.path;
  }

  EntityCreator creator() =>
      EntityCreator(baseOutputDir: '${tmp.path}/lib/src/domain/entities');

  test(
    'removing a middle field leaves the exact remaining getters, in order',
    () async {
      final path = writeEntity(
        'Foo',
        entitySrc(
          'Foo',
          'String get id;\n  String get name;\n  String get email;',
        ),
      );

      final result = await creator().removeField('Foo', 'id');

      expect(result.isSuccess, isTrue, reason: result.error);
      // Exact list, not just "does not contain id": kills a filter that keeps
      // the wrong member (== flip) or drops an extra one.
      expect(result.fields.map((f) => f.name).toList(), ['name', 'email']);
      final updated = File(path).readAsStringSync();
      expect(updated, contains('String get name;'));
      expect(updated, contains('String get email;'));
      expect(updated, isNot(contains('String get id;')));
    },
  );

  test('removing a field whose SETTER appears first keeps the surviving getter '
      '(setter-first regression)', () async {
    // $Foo { set id(String value); String get id; }: _findMemberToRemove
    // selects the setter (it appears first), the text removal keeps the
    // getter, and EntityResult.fields must keep that surviving getter too —
    // the name filter applies only when the selected member was the getter.
    final path = writeEntity(
      'Foo',
      entitySrc('Foo', '''
          set id(String value);
          String get id;
          String get name;
        '''),
    );

    final result = await creator().removeField('Foo', 'id');

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(
      result.fields.map((f) => f.name).toList(),
      ['id', 'name'],
      reason:
          'the getter named id was NOT the removed member (the setter '
          'was), so it must survive',
    );
    final updated = File(path).readAsStringSync();
    expect(updated, contains('String get id;'));
    expect(updated, isNot(contains('set id(')));
  });

  test('removing the last field leaves the earlier getters intact', () async {
    final path = writeEntity(
      'Foo',
      entitySrc(
        'Foo',
        'String get id;\n  String get name;\n  String get email;',
      ),
    );

    final result = await creator().removeField('Foo', 'email');

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(result.fields.map((f) => f.name).toList(), ['id', 'name']);
    expect(File(path).readAsStringSync(), isNot(contains('email')));
  });

  test('a multi-variable field declaration is not a getter and survives a '
      'getter removal', () async {
    // `final String a = 'a', b = 'b';` is a field, not a getter; removing the
    // getter `id` must leave the multi-var declaration and the other getters
    // untouched (the old re-parse agreed; the reuse must not over-remove).
    final path = writeEntity('Foo', '''
abstract class \$Foo {
  String get id;
  String get name;
  final String a = 'a', b = 'b';
}
''');

    final result = await creator().removeField('Foo', 'id');

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(result.fields.map((f) => f.name).toList(), ['name']);
    final updated = File(path).readAsStringSync();
    expect(updated, contains("final String a = 'a', b = 'b';"));
    expect(updated, contains('String get name;'));
    expect(updated, isNot(contains('String get id;')));
  });

  test('removing the only getter yields an empty remaining list', () async {
    final path = writeEntity('Foo', entitySrc('Foo', 'String get id;'));

    final result = await creator().removeField('Foo', 'id');

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(result.fields, isEmpty);
    expect(File(path).readAsStringSync(), isNot(contains('get id')));
  });

  test('the rewritten file still parses with no diagnostics', () async {
    final path = writeEntity(
      'Foo',
      entitySrc(
        'Foo',
        'String get id;\n  String get name;\n  String get email;',
      ),
    );

    final result = await creator().removeField('Foo', 'name');
    expect(result.isSuccess, isTrue, reason: result.error);

    final updated = File(path).readAsStringSync();
    expect(parseString(content: updated).errors, isEmpty);
  });
}
